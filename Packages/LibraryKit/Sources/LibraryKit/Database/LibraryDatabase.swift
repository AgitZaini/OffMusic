import Foundation
import GRDB

/// Pemilik koneksi database perpustakaan.
///
/// Semua akses lewat `DatabasePool`/`DatabaseQueue` milik GRDB — jangan bikin
/// lock sendiri. GRDB sudah menyerialkan penulisan dan mengizinkan pembacaan
/// paralel di mode WAL.
public struct LibraryDatabase: Sendable {

    /// Antrean baca/tulis. Dibuka publik supaya lapisan di atasnya bisa
    /// memakai `ValueObservation` untuk mengalirkan perubahan ke SwiftUI.
    public let writer: any DatabaseWriter

    // MARK: - Membuka

    /// Lokasi default: `~/Library/Application Support/OffMusic/library.db`.
    public static func defaultURL(fileManager: FileManager = .default) throws -> URL {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let folder = support.appendingPathComponent("OffMusic", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("library.db")
    }

    /// Membuka database di disk dan menjalankan migrasi yang tertunda.
    public static func open(at url: URL) throws -> LibraryDatabase {
        let pool: DatabasePool
        do {
            pool = try DatabasePool(path: url.path, configuration: makeConfiguration())
        } catch {
            throw LibraryError.cannotOpenDatabase(path: url.path, reason: error.localizedDescription)
        }
        return try migrated(LibraryDatabase(writer: pool))
    }

    /// Database di memori — dipakai uji, dan pratinjau SwiftUI.
    public static func inMemory() throws -> LibraryDatabase {
        let queue = try DatabaseQueue(configuration: makeConfiguration())
        return try migrated(LibraryDatabase(writer: queue))
    }

    public init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    private static func migrated(_ database: LibraryDatabase) throws -> LibraryDatabase {
        do {
            try Migrations.makeMigrator().migrate(database.writer)
        } catch {
            throw LibraryError.migrationFailed(reason: error.localizedDescription)
        }
        return database
    }

    // MARK: - Konfigurasi

    /// PRAGMA yang di `schema.sql` ditulis di bagian atas berkas. Semuanya
    /// setelan koneksi, jadi tempatnya di sini — bukan di dalam migrasi, yang
    /// hanya jalan sekali.
    public static func makeConfiguration() -> Configuration {
        var config = Configuration()

        config.prepareDatabase { db in
            // GRDB sudah menyalakan foreign_keys, tapi ditulis eksplisit supaya
            // tidak bergantung pada defaultnya.
            try db.execute(sql: "PRAGMA foreign_keys = ON")
            // WAL: pembacaan tidak memblokir penulisan. Wajib untuk DatabasePool.
            try db.execute(sql: "PRAGMA journal_mode = WAL")
            try db.execute(sql: "PRAGMA synchronous = NORMAL")
            // Batas waktu tunggu kalau ada penulis lain.
            try db.execute(sql: "PRAGMA busy_timeout = 5000")
        }

        return config
    }
}
