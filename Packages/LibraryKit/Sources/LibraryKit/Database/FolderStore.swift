import Foundation
import GRDB

/// Folder yang dipantau perpustakaan — tabel `library_folders`.
public struct FolderStore: Sendable {

    let database: LibraryDatabase
    private var writer: any DatabaseWriter { database.writer }

    public init(database: LibraryDatabase) {
        self.database = database
    }

    public struct Folder: Sendable, Equatable, Identifiable, FetchableRecord {
        public let id: Int64
        public let path: String
        public let isWatched: Bool
        public let lastScanAt: Date?

        public init(row: Row) {
            id = row["id"]
            path = row["path"]
            isWatched = (row["is_watched"] as Int? ?? 1) != 0
            lastScanAt = (row["last_scan_at"] as Int64?).map {
                Date(timeIntervalSince1970: TimeInterval($0))
            }
        }
    }

    /// Menambahkan folder. Path dinormalkan tanpa garis miring di akhir supaya
    /// `/Music` dan `/Music/` tidak jadi dua baris berbeda.
    @discardableResult
    public func add(path: String, isWatched: Bool = true) async throws -> Int64 {
        let normalized = Self.normalize(path)
        return try await writer.write { db in
            if let id = try Int64.fetchOne(
                db, sql: "SELECT id FROM library_folders WHERE path = ?", arguments: [normalized]
            ) {
                return id
            }
            try db.execute(sql: """
                INSERT INTO library_folders (path, is_watched) VALUES (?, ?)
                """, arguments: [normalized, isWatched ? 1 : 0])
            return db.lastInsertedRowID
        }
    }

    public func remove(path: String) async throws {
        let normalized = Self.normalize(path)
        try await writer.write { db in
            try db.execute(
                sql: "DELETE FROM library_folders WHERE path = ?", arguments: [normalized]
            )
        }
    }

    public func all() async throws -> [Folder] {
        try await writer.read { db in
            try Folder.fetchAll(db, sql: "SELECT * FROM library_folders ORDER BY path")
        }
    }

    public func markScanned(path: String, at date: Date = Date()) async throws {
        let normalized = Self.normalize(path)
        try await writer.write { db in
            try db.execute(sql: """
                UPDATE library_folders SET last_scan_at = ? WHERE path = ?
                """, arguments: [Int64(date.timeIntervalSince1970), normalized])
        }
    }

    /// Bentuk kanonik sebuah path: symlink diresolusi dan garis miring di akhir
    /// dibuang.
    ///
    /// Resolusi symlink bukan kerapian belaka — ia wajib. `FileManager`
    /// mengembalikan path yang **sudah** diresolusi saat menelusuri folder
    /// (`/private/var/...`), sementara path yang diketik pengguna atau
    /// dikembalikan panel pemilih folder belum (`/var/...`). Kalau keduanya
    /// disimpan apa adanya, pencocokan berbasis prefix tidak akan pernah cocok:
    /// pemindaian inkremental tidak mengenali satu pun berkas lama, sehingga
    /// seluruh perpustakaan dibaca ulang setiap kali dan tidak ada berkas hilang
    /// yang terdeteksi. Ini kena ke folder mana pun di bawah symlink —
    /// `/tmp`, atau folder musik yang ditautkan ke drive eksternal.
    public static func normalize(_ path: String) -> String {
        let standardized = (path as NSString).standardizingPath
        var result = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}
