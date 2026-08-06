import Foundation
import GRDB

/// Playlist dan urutannya.
///
/// `playlist_tracks.position` bertipe REAL, bukan INTEGER: menyisipkan track
/// antara posisi 1.0 dan 2.0 cukup memakai 1.5, jadi drag-and-drop tidak perlu
/// menulis ulang seluruh baris playlist.
public struct PlaylistStore: Sendable {

    let database: LibraryDatabase
    private var writer: any DatabaseWriter { database.writer }

    public init(database: LibraryDatabase) {
        self.database = database
    }

    /// Batas kepadatan. Pembagian titik-tengah berulang akhirnya kehabisan
    /// presisi Double; begitu jarak antar-posisi turun di bawah ini, seluruh
    /// playlist dinomori ulang. Hanya di titik itu, bukan setiap kali menyisip.
    static let minimumGap = 0.0001

    // MARK: - Playlist

    public struct Playlist: Sendable, Equatable, Identifiable, FetchableRecord {
        public let id: Int64
        public let name: String
        public let description: String?
        public let trackCount: Int
        public let totalDurationMS: Int
        public let updatedAt: Date?

        public init(row: Row) {
            id = row["id"]
            name = row["name"]
            description = row["description"]
            trackCount = row["track_count"] ?? 0
            totalDurationMS = row["total_duration_ms"] ?? 0
            updatedAt = (row["updated_at"] as Int64?).map {
                Date(timeIntervalSince1970: TimeInterval($0))
            }
        }
    }

    public func all() async throws -> [Playlist] {
        try await writer.read { db in
            // Jumlah lagu dihitung di SQL, bukan dengan memuat isi tiap playlist
            // ke memori lalu menghitungnya di Swift.
            try Playlist.fetchAll(db, sql: """
                SELECT p.id, p.name, p.description, p.updated_at,
                       COUNT(pt.track_id) AS track_count,
                       COALESCE(SUM(t.duration_ms), 0) AS total_duration_ms
                FROM playlists p
                LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
                LEFT JOIN tracks t ON t.id = pt.track_id
                GROUP BY p.id
                ORDER BY p.name COLLATE NOCASE
                """)
        }
    }

    public func rename(playlistID: Int64, to name: String) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE playlists SET name = ?, updated_at = unixepoch() WHERE id = ?
                """, arguments: [name, playlistID])
        }
    }

    @discardableResult
    public func create(name: String, description: String? = nil) async throws -> Int64 {
        try await writer.write { db in
            try db.execute(
                sql: "INSERT INTO playlists (name, description) VALUES (?, ?)",
                arguments: [name, description]
            )
            return db.lastInsertedRowID
        }
    }

    public func delete(playlistID: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM playlists WHERE id = ?", arguments: [playlistID])
        }
    }

    public func tracks(inPlaylist playlistID: Int64) async throws -> [Track] {
        try await writer.read { db in
            try Track.fetchAll(db, sql: """
                SELECT v.* FROM playlist_tracks pt
                JOIN v_tracks v ON v.id = pt.track_id
                WHERE pt.playlist_id = ?
                ORDER BY pt.position
                """, arguments: [playlistID])
        }
    }

    // MARK: - Menyisipkan

    /// Menambahkan di akhir playlist.
    public func append(trackID: Int64, toPlaylist playlistID: Int64) async throws {
        try await writer.write { db in
            let last = try Double.fetchOne(db, sql: """
                SELECT MAX(position) FROM playlist_tracks WHERE playlist_id = ?
                """, arguments: [playlistID]) ?? 0
            try Self.insert(trackID: trackID, playlistID: playlistID, position: last + 1, in: db)
        }
    }

    /// Menyisipkan pada indeks tertentu (0 = paling awal).
    ///
    /// Posisi barunya adalah titik tengah antara tetangga kiri dan kanan, jadi
    /// baris lain tidak tersentuh sama sekali.
    public func insert(trackID: Int64, toPlaylist playlistID: Int64, atIndex index: Int) async throws {
        try await writer.write { db in
            let positions = try Double.fetchAll(db, sql: """
                SELECT position FROM playlist_tracks WHERE playlist_id = ? ORDER BY position
                """, arguments: [playlistID])

            let clamped = max(0, min(index, positions.count))
            let before = clamped > 0 ? positions[clamped - 1] : nil
            let after = clamped < positions.count ? positions[clamped] : nil

            let position: Double
            switch (before, after) {
            case (nil, nil):            position = 1
            case (nil, let after?):     position = after - 1
            case (let before?, nil):    position = before + 1
            case (let before?, let after?):
                if after - before < Self.minimumGap {
                    // Kehabisan ruang di antara keduanya — nomori ulang dulu,
                    // baru sisipkan pada celah yang sudah lega kembali.
                    try Self.renumber(playlistID: playlistID, in: db)
                    let refreshed = try Double.fetchAll(db, sql: """
                        SELECT position FROM playlist_tracks WHERE playlist_id = ? ORDER BY position
                        """, arguments: [playlistID])
                    let lo = clamped > 0 ? refreshed[clamped - 1] : 0
                    let hi = clamped < refreshed.count ? refreshed[clamped] : lo + 2
                    position = (lo + hi) / 2
                } else {
                    position = (before + after) / 2
                }
            }

            try Self.insert(trackID: trackID, playlistID: playlistID, position: position, in: db)
        }
    }

    private static func insert(
        trackID: Int64,
        playlistID: Int64,
        position: Double,
        in db: Database
    ) throws {
        try db.execute(sql: """
            INSERT INTO playlist_tracks (playlist_id, track_id, position)
            VALUES (?, ?, ?)
            ON CONFLICT (playlist_id, track_id) DO UPDATE SET position = excluded.position
            """, arguments: [playlistID, trackID, position])

        try db.execute(
            sql: "UPDATE playlists SET updated_at = unixepoch() WHERE id = ?",
            arguments: [playlistID]
        )
    }

    // MARK: - Memindahkan & menghapus

    /// Memindahkan satu track ke indeks baru. Hanya satu baris yang ditulis.
    public func move(trackID: Int64, inPlaylist playlistID: Int64, toIndex index: Int) async throws {
        try await writer.write { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT track_id, position FROM playlist_tracks
                WHERE playlist_id = ? ORDER BY position
                """, arguments: [playlistID])

            let others = rows.filter { ($0["track_id"] as Int64) != trackID }
            let clamped = max(0, min(index, others.count))
            let before = clamped > 0 ? (others[clamped - 1]["position"] as Double) : nil
            let after = clamped < others.count ? (others[clamped]["position"] as Double) : nil

            let position: Double
            switch (before, after) {
            case (nil, nil):         position = 1
            case (nil, let after?):  position = after - 1
            case (let before?, nil): position = before + 1
            case (let before?, let after?):
                if after - before < Self.minimumGap {
                    try Self.renumber(playlistID: playlistID, in: db)
                    let refreshed = try Row.fetchAll(db, sql: """
                        SELECT track_id, position FROM playlist_tracks
                        WHERE playlist_id = ? ORDER BY position
                        """, arguments: [playlistID])
                        .filter { ($0["track_id"] as Int64) != trackID }
                    let lo = clamped > 0 ? (refreshed[clamped - 1]["position"] as Double) : 0
                    let hi = clamped < refreshed.count ? (refreshed[clamped]["position"] as Double) : lo + 2
                    position = (lo + hi) / 2
                } else {
                    position = (before + after) / 2
                }
            }

            try db.execute(sql: """
                UPDATE playlist_tracks SET position = ?
                WHERE playlist_id = ? AND track_id = ?
                """, arguments: [position, playlistID, trackID])
        }
    }

    public func remove(trackID: Int64, fromPlaylist playlistID: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                DELETE FROM playlist_tracks WHERE playlist_id = ? AND track_id = ?
                """, arguments: [playlistID, trackID])
        }
    }

    // MARK: - Renumber

    /// Menomori ulang jadi 1, 2, 3, … Dipanggil **hanya** kalau celah antar
    /// posisi sudah terlalu rapat — bukan rutin setiap kali menyisip.
    static func renumber(playlistID: Int64, in db: Database) throws {
        let trackIDs = try Int64.fetchAll(db, sql: """
            SELECT track_id FROM playlist_tracks WHERE playlist_id = ? ORDER BY position
            """, arguments: [playlistID])

        for (index, trackID) in trackIDs.enumerated() {
            try db.execute(sql: """
                UPDATE playlist_tracks SET position = ?
                WHERE playlist_id = ? AND track_id = ?
                """, arguments: [Double(index + 1), playlistID, trackID])
        }
    }

    /// Dipakai uji dan perawatan.
    public func renumber(playlistID: Int64) async throws {
        try await writer.write { db in
            try Self.renumber(playlistID: playlistID, in: db)
        }
    }
}
