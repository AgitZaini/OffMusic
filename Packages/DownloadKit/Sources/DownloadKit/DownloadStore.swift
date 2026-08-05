import Foundation
import GRDB
import LibraryKit
import ArchiveKit

/// Antrian unduhan yang tersimpan di database.
///
/// Antriannya bertahan setelah aplikasi ditutup: `bytes_done` dan `etag`
/// tersimpan per baris, jadi unduhan yang terputus bisa dilanjutkan dari titik
/// terakhir alih-alih diulang dari nol.
public struct DownloadStore: Sendable {

    let database: LibraryDatabase
    private let library: LibraryStore
    private var writer: any DatabaseWriter { database.writer }

    public init(database: LibraryDatabase) {
        self.database = database
        self.library = LibraryStore(database: database)
    }

    // MARK: - Memasukkan ke antrian

    /// Memasukkan satu track Internet Archive ke antrian.
    ///
    /// Barisnya di tabel `tracks` **langsung dibuat** dengan `file_path` NULL,
    /// jadi lagunya muncul di perpustakaan seketika dan ditandai belum diunduh.
    /// Lisensi dan atribusi ikut tersimpan di titik ini, bukan menunggu
    /// unduhannya selesai — kalau ditunda, track yang unduhannya gagal akan
    /// tersimpan tanpa kredit, dan itu membuat pemakaian CC-BY tidak sah.
    @discardableResult
    public func enqueue(
        _ track: RemoteTrack,
        into destinationFolder: URL,
        priority: Int = 0
    ) async throws -> Int64 {
        guard let url = track.downloadURL else {
            throw DownloadError.invalidURL(fileName: track.fileName)
        }

        let destination = Self.destinationURL(for: track, in: destinationFolder)
        let temporary = destination.appendingPathExtension("partial")

        let trackID = try await library.upsertTrack(TrackDraft(
            title: track.title,
            artistName: track.artist,
            albumTitle: track.album,
            albumArtistName: track.albumArtist,
            trackNo: track.trackNo,
            discNo: track.discNo,
            durationMS: track.durationMS ?? 0,
            year: track.year,
            genre: track.genre,
            filePath: nil,                       // belum ada di disk
            source: "archive_org",
            sourceID: track.itemIdentifier,
            sourceFile: track.fileName,
            sourceURL: url.absoluteString,
            license: track.license.code,
            attribution: track.attribution
        ))

        return try await writer.write { db in
            // Index unik `idx_downloads_target` mencegah pekerjaan kembar yang
            // masih aktif; kalau sudah ada, pakai yang itu.
            if let existing = try Int64.fetchOne(db, sql: """
                SELECT id FROM downloads
                WHERE source = ? AND identifier = ? AND file_name = ?
                  AND status NOT IN ('completed','cancelled')
                """, arguments: ["archive_org", track.itemIdentifier, track.fileName]) {
                return existing
            }

            try db.execute(sql: """
                INSERT INTO downloads (
                    track_id, source, identifier, file_name, url, display_title,
                    dest_path, temp_path, priority, bytes_total, expected_md5
                ) VALUES (?, 'archive_org', ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [
                    trackID, track.itemIdentifier, track.fileName, url.absoluteString,
                    track.title, destination.path, temporary.path, priority,
                    track.sizeBytes.map { Int64($0) }, track.md5
                ])
            return db.lastInsertedRowID
        }
    }

    /// `<folder>/<Artis>/<Album>/<nama berkas>`.
    ///
    /// Komponen path dibersihkan dari `/` dan `:` — judul album dan nama artis
    /// di Internet Archive rutin mengandung keduanya, dan tanpa dibersihkan
    /// mereka memecah struktur folder.
    static func destinationURL(for track: RemoteTrack, in folder: URL) -> URL {
        let artist = sanitize(track.albumArtist ?? track.artist ?? "Artis Tidak Diketahui")
        let album = sanitize(track.album ?? track.itemIdentifier)
        let file = sanitize(track.fileName)
        return folder
            .appendingPathComponent(artist, isDirectory: true)
            .appendingPathComponent(album, isDirectory: true)
            .appendingPathComponent(file)
    }

    static func sanitize(_ component: String) -> String {
        let cleaned = component
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\u{0}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Nama yang diawali titik akan tersembunyi di Finder dan dilewati scanner.
        let safe = cleaned.hasPrefix(".") ? String(cleaned.dropFirst()) : cleaned
        return safe.isEmpty ? "Tanpa Nama" : String(safe.prefix(180))
    }

    // MARK: - Membaca antrian

    public func job(id: Int64) async throws -> DownloadJob? {
        try await writer.read { db in
            try DownloadJob.fetchOne(db, sql: "SELECT * FROM downloads WHERE id = ?", arguments: [id])
        }
    }

    public func allJobs() async throws -> [DownloadJob] {
        try await writer.read { db in
            try DownloadJob.fetchAll(db, sql: """
                SELECT * FROM downloads ORDER BY
                    CASE status WHEN 'downloading' THEN 0 WHEN 'queued' THEN 1 ELSE 2 END,
                    priority DESC, created_at
                """)
        }
    }

    /// Mengambil pekerjaan berikutnya dan langsung menandainya `downloading`,
    /// dalam satu transaksi.
    ///
    /// Penandaan harus terjadi di transaksi yang sama dengan pemilihannya —
    /// kalau dipisah, dua pekerja bisa mengambil baris yang sama dan mengunduh
    /// berkas yang sama dua kali.
    public func claimNext(limit: Int, now: Date = Date()) async throws -> [DownloadJob] {
        try await writer.write { db in
            let epoch = Int64(now.timeIntervalSince1970)
            let jobs = try DownloadJob.fetchAll(db, sql: """
                SELECT * FROM downloads
                WHERE status = 'queued'
                   OR (status = 'failed' AND attempts < max_attempts
                       AND (next_retry_at IS NULL OR next_retry_at <= ?))
                ORDER BY priority DESC, created_at
                LIMIT ?
                """, arguments: [epoch, limit])

            for job in jobs {
                try db.execute(sql: """
                    UPDATE downloads
                    SET status = 'downloading', started_at = COALESCE(started_at, ?)
                    WHERE id = ?
                    """, arguments: [epoch, job.id])
            }
            return jobs
        }
    }

    // MARK: - Memperbarui kemajuan

    public func updateProgress(
        id: Int64,
        bytesDone: Int64,
        bytesTotal: Int64? = nil,
        etag: String? = nil,
        supportsRange: Bool? = nil
    ) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE downloads SET
                    bytes_done = ?,
                    bytes_total = COALESCE(?, bytes_total),
                    etag = COALESCE(?, etag),
                    supports_range = COALESCE(?, supports_range)
                WHERE id = ?
                """, arguments: [bytesDone, bytesTotal, etag,
                                 supportsRange.map { $0 ? 1 : 0 }, id])
        }
    }

    /// Menandai selesai, sekaligus mengisi `file_path` pada baris track-nya.
    ///
    /// Inilah titik ketika sebuah track berubah dari "dikenal tapi belum ada"
    /// menjadi bisa diputar. Lisensi dan atribusinya sudah terisi sejak
    /// dimasukkan ke antrian, jadi tidak ada jendela waktu di mana track bisa
    /// diputar tanpa kredit.
    public func markCompleted(id: Int64, fileSize: Int64, now: Date = Date()) async throws {
        try await writer.write { db in
            guard let job = try DownloadJob.fetchOne(
                db, sql: "SELECT * FROM downloads WHERE id = ?", arguments: [id]
            ) else { return }

            try db.execute(sql: """
                UPDATE downloads
                SET status = 'completed', completed_at = ?, bytes_done = ?, error_message = NULL
                WHERE id = ?
                """, arguments: [Int64(now.timeIntervalSince1970), fileSize, id])

            guard let trackID = job.trackID else { return }
            let mtime = (try? FileManager.default.attributesOfItem(atPath: job.destinationPath))
                .flatMap { $0[.modificationDate] as? Date }
                .map { Int64($0.timeIntervalSince1970) }

            try db.execute(sql: """
                UPDATE tracks SET file_path = ?, file_size = ?, file_mtime = ?
                WHERE id = ?
                """, arguments: [job.destinationPath, fileSize, mtime, trackID])
        }
    }

    public func markFailed(
        id: Int64,
        error: String,
        retryAt: Date?,
        now: Date = Date()
    ) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE downloads SET
                    status = 'failed',
                    attempts = attempts + 1,
                    error_message = ?,
                    next_retry_at = ?
                WHERE id = ?
                """, arguments: [error, retryAt.map { Int64($0.timeIntervalSince1970) }, id])
        }
    }

    public func setStatus(id: Int64, _ status: DownloadJob.Status) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE downloads SET status = ? WHERE id = ?",
                arguments: [status.rawValue, id]
            )
        }
    }

    /// Membatalkan pekerjaan dan membuang berkas separuhnya.
    public func cancel(id: Int64) async throws {
        let job = try await self.job(id: id)
        try await setStatus(id: id, .cancelled)
        if let job {
            try? FileManager.default.removeItem(atPath: job.temporaryPath)
        }
    }

    /// Mengembalikan pekerjaan yang tertinggal berstatus `downloading` ke
    /// antrian.
    ///
    /// Dipanggil saat aplikasi mulai: kalau aplikasi tertutup paksa di tengah
    /// unduhan, barisnya tertinggal `downloading` selamanya dan tidak akan
    /// pernah diambil pekerja mana pun lagi.
    @discardableResult
    public func requeueStaleJobs() async throws -> Int {
        try await writer.write { db in
            try db.execute(sql: "UPDATE downloads SET status = 'queued' WHERE status = 'downloading'")
            return db.changesCount
        }
    }
}
