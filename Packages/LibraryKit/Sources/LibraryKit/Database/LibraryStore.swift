import Foundation
import GRDB

/// Pembacaan dan penulisan perpustakaan.
///
/// Semua pembacaan daftar lewat view `v_tracks` dan `v_albums`, tidak pernah
/// dari tabel mentah — view sudah menggabungkan artist dan album serta
/// menghitung `is_offline`.
public struct LibraryStore: Sendable {

    let database: LibraryDatabase
    private var writer: any DatabaseWriter { database.writer }

    public init(database: LibraryDatabase) {
        self.database = database
    }

    // MARK: - Menyisipkan track

    /// Menyisipkan track baru atau memperbarui yang sudah ada, sekalian
    /// menyelesaikan baris artist dan album-nya.
    ///
    /// Identitas track ditentukan dua index unik di `schema.sql`: `file_path`
    /// untuk berkas lokal, dan `(source, source_id, source_file)` untuk track
    /// asal Internet Archive. Track hasil pencarian yang belum diunduh hanya
    /// punya yang kedua.
    @discardableResult
    public func upsertTrack(_ draft: TrackDraft) async throws -> Int64 {
        try await writer.write { db in
            try Self.upsertTrack(draft, in: db)
        }
    }

    /// Versi banyak-sekaligus. Satu transaksi untuk seluruh batch — scanner
    /// perpustakaan 50.000 track tidak boleh membuka transaksi per berkas.
    @discardableResult
    public func upsertTracks(_ drafts: [TrackDraft]) async throws -> [Int64] {
        try await writer.write { db in
            try drafts.map { try Self.upsertTrack($0, in: db) }
        }
    }

    static func upsertTrack(_ draft: TrackDraft, in db: Database) throws -> Int64 {
        let trackArtistID = try artistID(for: draft.artistName, in: db)
        // Album dikelompokkan lewat album artist, bukan track artist.
        let albumArtistID = try artistID(for: draft.albumArtistName ?? draft.artistName, in: db)
        let albumID = try self.albumID(
            title: draft.albumTitle,
            artistID: albumArtistID,
            year: draft.year,
            isCompilation: draft.isCompilation,
            in: db
        )

        let existingID = try findExistingTrackID(draft, in: db)
        let mtime = draft.fileMTime.map { Int64($0.timeIntervalSince1970) }

        let arguments: StatementArguments = [
            draft.title,
            Normalize.sortKeyOrFallback(draft.title, fallback: draft.filePath ?? draft.title),
            albumID, trackArtistID,
            draft.trackNo, draft.discNo, draft.durationMS, draft.year, draft.genre,
            draft.filePath, draft.fileSize, mtime, draft.contentHash,
            draft.codec, draft.bitrate, draft.sampleRate, draft.channels,
            draft.source, draft.sourceID, draft.sourceFile, draft.sourceURL,
            draft.license, draft.attribution
        ]

        let trackID: Int64
        if let existingID {
            try db.execute(sql: """
                UPDATE tracks SET
                    title = ?, sort_title = ?, album_id = ?, artist_id = ?,
                    track_no = ?, disc_no = ?, duration_ms = ?, year = ?, genre = ?,
                    file_path = ?, file_size = ?, file_mtime = ?, content_hash = ?,
                    codec = ?, bitrate = ?, sample_rate = ?, channels = ?,
                    source = ?, source_id = ?, source_file = ?, source_url = ?,
                    license = ?, attribution = ?
                WHERE id = ?
                """, arguments: arguments + [existingID])
            trackID = existingID
        } else {
            try db.execute(sql: """
                INSERT INTO tracks (
                    title, sort_title, album_id, artist_id,
                    track_no, disc_no, duration_ms, year, genre,
                    file_path, file_size, file_mtime, content_hash,
                    codec, bitrate, sample_rate, channels,
                    source, source_id, source_file, source_url,
                    license, attribution
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: arguments)
            trackID = db.lastInsertedRowID
        }

        try reindex(trackID: trackID, in: db)
        return trackID
    }

    private static func findExistingTrackID(_ draft: TrackDraft, in db: Database) throws -> Int64? {
        if let filePath = draft.filePath,
           let id = try Int64.fetchOne(
               db,
               sql: "SELECT id FROM tracks WHERE file_path = ?",
               arguments: [filePath]
           ) {
            return id
        }
        if let sourceID = draft.sourceID {
            return try Int64.fetchOne(db, sql: """
                SELECT id FROM tracks
                WHERE source = ? AND source_id = ? AND source_file IS ?
                """, arguments: [draft.source, sourceID, draft.sourceFile])
        }
        return nil
    }

    // MARK: - Artist & album

    static func artistID(for name: String?, in db: Database) throws -> Int64? {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let sortName = Normalize.sortKey(name)
        guard !sortName.isEmpty else { return nil }

        if let id = try Int64.fetchOne(
            db,
            sql: "SELECT id FROM artists WHERE sort_name = ?",
            arguments: [sortName]
        ) {
            return id
        }
        try db.execute(
            sql: "INSERT INTO artists (name, sort_name) VALUES (?, ?)",
            arguments: [name, sortName]
        )
        return db.lastInsertedRowID
    }

    /// Kunci identitas album: `sort_title` + album artist.
    ///
    /// Kalau dikelompokkan hanya lewat judul, semua album bernama
    /// "Greatest Hits" dari artis berbeda akan menyatu. Index unik di
    /// `schema.sql` memakai `COALESCE(artist_id, -1)`, jadi pencarian di sini
    /// harus memakai bentuk yang sama supaya album tanpa artist tetap ketemu.
    static func albumID(
        title: String?,
        artistID: Int64?,
        year: Int?,
        isCompilation: Bool,
        in db: Database
    ) throws -> Int64? {
        guard let title, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let sortTitle = Normalize.sortKeyOrFallback(title, fallback: title)

        if let id = try Int64.fetchOne(db, sql: """
            SELECT id FROM albums
            WHERE sort_title = ? AND COALESCE(artist_id, -1) = COALESCE(?, -1)
            """, arguments: [sortTitle, artistID]) {
            // Tahun kadang baru muncul dari track kedua dan seterusnya.
            if let year {
                try db.execute(
                    sql: "UPDATE albums SET year = COALESCE(year, ?) WHERE id = ?",
                    arguments: [year, id]
                )
            }
            return id
        }

        try db.execute(sql: """
            INSERT INTO albums (title, sort_title, artist_id, year, is_compilation)
            VALUES (?, ?, ?, ?, ?)
            """, arguments: [title, sortTitle, artistID, year, isCompilation ? 1 : 0])
        return db.lastInsertedRowID
    }

    // MARK: - Indeks pencarian

    /// Tabel `tracks_fts` bersifat contentless, jadi isinya **wajib diperbarui
    /// manual** setiap kali track disisipkan atau judul/artis/albumnya berubah.
    /// Yang otomatis hanya penghapusan, lewat trigger `BEFORE DELETE`.
    ///
    /// `rowid` selalu sama dengan `tracks.id`.
    static func reindex(trackID: Int64, in db: Database) throws {
        guard let row = try Row.fetchOne(db, sql: """
            SELECT title, artist_name, album_title FROM v_tracks WHERE id = ?
            """, arguments: [trackID]) else { return }

        try db.execute(sql: "DELETE FROM tracks_fts WHERE rowid = ?", arguments: [trackID])
        try db.execute(sql: """
            INSERT INTO tracks_fts (rowid, title, artist_name, album_title)
            VALUES (?, ?, ?, ?)
            """, arguments: [
                trackID,
                row["title"] as String? ?? "",
                row["artist_name"] as String? ?? "",
                row["album_title"] as String? ?? ""
            ])
    }

    // MARK: - Membaca

    public func track(id: Int64) async throws -> Track? {
        try await writer.read { db in
            try Track.fetchOne(db, sql: "SELECT * FROM v_tracks WHERE id = ?", arguments: [id])
        }
    }

    public func allTracks(limit: Int? = nil) async throws -> [Track] {
        try await writer.read { db in
            // v_tracks tidak mengekspos sort_title, jadi urutannya lewat title.
            var sql = "SELECT * FROM v_tracks ORDER BY title COLLATE NOCASE"
            if let limit { sql += " LIMIT \(limit)" }
            return try Track.fetchAll(db, sql: sql)
        }
    }

    /// Isi album dengan urutan yang benar.
    public func tracks(inAlbum albumID: Int64) async throws -> [Track] {
        try await writer.read { db in
            try Track.fetchAll(db, sql: """
                SELECT * FROM v_tracks
                WHERE album_id = ?
                ORDER BY disc_no, track_no, title COLLATE NOCASE
                """, arguments: [albumID])
        }
    }

    public func albums() async throws -> [Album] {
        try await writer.read { db in
            try Album.fetchAll(db, sql: """
                SELECT * FROM v_albums ORDER BY title COLLATE NOCASE
                """)
        }
    }

    /// Hanya track yang benar-benar ada di disk — dipakai antrean pemutaran.
    public func offlineTracks() async throws -> [Track] {
        try await writer.read { db in
            try Track.fetchAll(db, sql: """
                SELECT * FROM v_tracks WHERE is_offline = 1
                ORDER BY title COLLATE NOCASE
                """)
        }
    }

    // MARK: - Pencarian

    /// Pencarian prefix: "beat" cocok dengan "Beatles".
    public func search(_ query: String, limit: Int = 50) async throws -> [Track] {
        guard let match = Self.ftsQuery(query) else { return [] }
        return try await writer.read { db in
            try Track.fetchAll(db, sql: """
                SELECT v.* FROM tracks_fts f
                JOIN v_tracks v ON v.id = f.rowid
                WHERE tracks_fts MATCH ?
                ORDER BY rank
                LIMIT ?
                """, arguments: [match, limit])
        }
    }

    /// Membangun query FTS5 yang aman dari masukan bebas pengguna.
    ///
    /// Tanpa ini, karakter seperti `"`, `*`, `(`, atau `OR` akan ditafsirkan
    /// sebagai sintaks FTS dan melempar error alih-alih mencari — pengguna yang
    /// mengetik `AC/DC` tidak sedang menulis query boolean.
    static func ftsQuery(_ raw: String) -> String? {
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        // Setiap token dikutip, lalu diberi * agar cocok sebagai prefix.
        return tokens.map { "\"\($0)\"*" }.joined(separator: " ")
    }

    // MARK: - Menghapus

    public func deleteTrack(id: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM tracks WHERE id = ?", arguments: [id])
        }
    }

    // MARK: - Dukungan pemindaian

    /// Peta `file_path` → `file_mtime` untuk berkas di bawah satu folder.
    ///
    /// Inilah dasar pemindaian inkremental: berkas yang mtime-nya tidak berubah
    /// tidak perlu dibuka sama sekali. Tanpa ini, memindai ulang perpustakaan
    /// 50.000 track berarti membuka 50.000 berkas setiap kali.
    public func fileModificationTimes(under folder: String) async throws -> [String: Int64?] {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return try await writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT file_path, file_mtime FROM tracks
                WHERE file_path IS NOT NULL AND file_path LIKE ? ESCAPE '\\'
                """, arguments: [Self.escapeLike(prefix) + "%"])

            return Dictionary(uniqueKeysWithValues: rows.map {
                ($0["file_path"] as String, $0["file_mtime"] as Int64?)
            })
        }
    }

    /// `LIKE` memperlakukan `%` dan `_` sebagai wildcard, dan nama folder boleh
    /// mengandung keduanya.
    static func escapeLike(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    /// Menghapus track lokal yang berkasnya sudah tidak ada di disk.
    ///
    /// Hanya `source = 'local'`: track hasil unduhan Internet Archive yang
    /// berkasnya hilang tetap dipertahankan sebagai baris tanpa `file_path`,
    /// supaya bisa diunduh ulang tanpa kehilangan riwayat dan favoritnya.
    @discardableResult
    public func pruneMissingFiles(under folder: String, keeping presentPaths: Set<String>) async throws -> Int {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return try await writer.write { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, file_path, source FROM tracks
                WHERE file_path IS NOT NULL AND file_path LIKE ? ESCAPE '\\'
                """, arguments: [Self.escapeLike(prefix) + "%"])

            var removed = 0
            for row in rows {
                let path = row["file_path"] as String
                guard !presentPaths.contains(path) else { continue }
                // `presentPaths` hanya berisi ekstensi yang dipindai, sementara
                // unduhan juga bisa berupa `.mp4`. Tidak ditelusuri bukan
                // berarti hilang.
                guard !FileManager.default.fileExists(atPath: path) else { continue }
                let id = row["id"] as Int64

                if (row["source"] as String? ?? "local") == "local" {
                    try db.execute(sql: "DELETE FROM tracks WHERE id = ?", arguments: [id])
                } else {
                    // Berasal dari unduhan: pertahankan barisnya, lupakan berkasnya.
                    try db.execute(sql: """
                        UPDATE tracks SET file_path = NULL, file_size = NULL, file_mtime = NULL
                        WHERE id = ?
                        """, arguments: [id])
                }
                removed += 1
            }
            return removed
        }
    }

    /// Album yang belum punya sampul, beserta satu berkas contoh untuk diekstrak.
    public func albumsNeedingArtwork() async throws -> [(albumID: Int64, filePath: String)] {
        try await writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT al.id AS album_id, MIN(t.file_path) AS file_path
                FROM albums al
                JOIN tracks t ON t.album_id = al.id
                WHERE al.artwork_path IS NULL AND t.file_path IS NOT NULL
                GROUP BY al.id
                """)
            .compactMap { row in
                guard let path = row["file_path"] as String? else { return nil }
                return (row["album_id"] as Int64, path)
            }
        }
    }

    public func setArtwork(albumID: Int64, path: String, hash: String) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE albums SET artwork_path = ?, artwork_hash = ? WHERE id = ?
                """, arguments: [path, hash, albumID])
        }
    }
}
