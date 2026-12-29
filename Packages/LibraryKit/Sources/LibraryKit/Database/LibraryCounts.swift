import GRDB

extension LibraryStore {
    /// Menghitung juga single yang tidak punya tag album, tanpa memuat daftar track.
    public func trackCounts() async throws -> (total: Int, offline: Int) {
        try await database.writer.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT COUNT(*) AS total, COUNT(file_path) AS offline FROM v_tracks
                """)
            return (row?["total"] ?? 0, row?["offline"] ?? 0)
        }
    }
}
