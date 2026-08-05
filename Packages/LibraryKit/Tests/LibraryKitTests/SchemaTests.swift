import Foundation
import Testing
import GRDB

/// Uji terhadap `schema.sql` mentah, lewat SQLite yang benar-benar dipakai GRDB
/// — bukan CLI `sqlite3`, yang versinya bisa berbeda dari SQLite sistem yang
/// di-link GRDB.
///
/// Begitu `Migrations.swift` ada (Fase 2), tambahkan uji yang membandingkan
/// hasil migrasi dengan hasil `schema.sql` supaya keduanya tidak melenceng.
@Suite("Skema database")
struct SchemaTests {

    /// schema.sql ada di akar repo, lima tingkat di atas berkas ini.
    static let schemaSQL: String = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // LibraryKitTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // LibraryKit
            .deletingLastPathComponent()   // Packages
            .deletingLastPathComponent()   // akar repo
            .appendingPathComponent("schema.sql")
        return try! String(contentsOf: url, encoding: .utf8)
    }()

    static func makeDatabase(recursiveTriggers: Bool = false) throws -> DatabaseQueue {
        var config = Configuration()
        if recursiveTriggers {
            config.prepareDatabase { db in
                try db.execute(sql: "PRAGMA recursive_triggers = ON")
            }
        }
        let dbQueue = try DatabaseQueue(configuration: config)
        try dbQueue.writeWithoutTransaction { db in
            try db.execute(sql: schemaSQL)
        }
        return dbQueue
    }

    @Test("SQLite yang dipakai GRDB mendukung contentless_delete (butuh 3.43+)")
    func sqliteSupportsContentlessDelete() throws {
        let dbQueue = try DatabaseQueue()
        let version = try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT sqlite_version()")!
        }
        let parts = version.split(separator: ".").compactMap { Int($0) }
        #expect(
            parts[0] > 3 || (parts[0] == 3 && parts[1] >= 43),
            "SQLite \(version) terlalu lama untuk contentless_delete = 1"
        )

        // Bukti langsung, bukan sekadar perbandingan angka versi.
        try dbQueue.write { db in
            try db.execute(sql: """
                CREATE VIRTUAL TABLE probe USING fts5(a, content='', contentless_delete=1);
                INSERT INTO probe(rowid, a) VALUES (1, 'halo');
                DELETE FROM probe WHERE rowid = 1;
                """)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM probe") == 0)
        }
    }

    @Test("schema.sql terpasang bersih")
    func schemaApplies() throws {
        let dbQueue = try Self.makeDatabase()
        let tabel = try dbQueue.read { db in
            try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                ORDER BY name
                """)
        }
        #expect(tabel.contains("tracks"))
        #expect(tabel.contains("downloads"))
        // Tabel jembatan sengaja dibuang: tracks_fts.rowid == tracks.id.
        #expect(!tabel.contains("tracks_fts_map"))
    }

    /// Regresi cacat A. Dulu gagal karena dua sebab bertumpuk: cascade foreign
    /// key menghapus baris jembatan sebelum trigger AFTER DELETE sempat
    /// membacanya, dan tabel FTS contentless menolak DELETE tanpa
    /// contentless_delete = 1. Akibatnya track yang dihapus tetap muncul di
    /// hasil pencarian selamanya.
    @Test("menghapus track ikut menghapus baris FTS-nya")
    func deletingTrackRemovesFTSRow() throws {
        let dbQueue = try Self.makeDatabase()

        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO artists (id, name, sort_name) VALUES (1, 'Grateful Dead', 'grateful dead');
                INSERT INTO albums  (id, title, sort_title, artist_id) VALUES (1, 'Cornell 77', 'cornell 77', 1);
                INSERT INTO tracks  (id, title, sort_title, artist_id, album_id) VALUES (1, 'Bertha', 'bertha', 1, 1);
                INSERT INTO tracks_fts (rowid, title, artist_name, album_title)
                VALUES (1, 'Bertha', 'Grateful Dead', 'Cornell 77');
                """)
        }

        let sebelum = try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT count(*) FROM tracks_fts WHERE tracks_fts MATCH 'bert*'")!
        }
        #expect(sebelum == 1, "persiapan gagal: baris FTS tidak tersimpan")

        try dbQueue.write { db in
            try db.execute(sql: "DELETE FROM tracks WHERE id = 1")
        }

        let sesudah = try dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT count(*) FROM tracks_fts WHERE tracks_fts MATCH 'bert*'")!
        }
        #expect(sesudah == 0, "baris FTS tertinggal — pencarian akan mengembalikan track hantu")
    }

    /// Regresi cacat B. Trigger `trg_tracks_updated` berisi UPDATE ke tabel yang
    /// sama, jadi ia memanggil dirinya sendiri saat recursive_triggers menyala.
    @Test("update track tidak memicu rekursi trigger (recursive_triggers ON)")
    func updateDoesNotRecurse() throws {
        let dbQueue = try Self.makeDatabase(recursiveTriggers: true)
        try dbQueue.write { db in
            // Ditulis dan diperbarui pada detik yang sama — inilah kasus yang
            // membuat penjaga "NEW.updated_at = OLD.updated_at" saja tidak cukup.
            try db.execute(sql: """
                INSERT INTO tracks (id, title, sort_title) VALUES (1, 'Bertha', 'bertha');
                UPDATE tracks SET title = 'Bertha (live)' WHERE id = 1;
                """)
            #expect(try String.fetchOne(db, sql: "SELECT title FROM tracks WHERE id = 1") == "Bertha (live)")
        }
    }

    @Test("stempel waktu lama diperbarui trigger")
    func staleUpdatedAtIsRefreshed() throws {
        let dbQueue = try Self.makeDatabase()
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO tracks (id, title, sort_title) VALUES (1, 'Bertha', 'bertha');
                UPDATE tracks SET updated_at = 100 WHERE id = 1;
                UPDATE tracks SET title = 'Bertha (2)' WHERE id = 1;
                """)
            let updatedAt = try Int.fetchOne(db, sql: "SELECT updated_at FROM tracks WHERE id = 1")!
            #expect(updatedAt > 1_000_000_000, "trigger tidak memperbarui stempel waktu lama")
        }
    }

    @Test("updated_at yang ditetapkan pemanggil tidak ditimpa")
    func explicitUpdatedAtIsRespected() throws {
        let dbQueue = try Self.makeDatabase()
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO tracks (id, title, sort_title) VALUES (1, 'Bertha', 'bertha');
                UPDATE tracks SET title = 'X', updated_at = 999 WHERE id = 1;
                """)
            #expect(
                try Int.fetchOne(db, sql: "SELECT updated_at FROM tracks WHERE id = 1") == 999,
                "scanner yang menyalin mtime berkas akan dibatalkan diam-diam"
            )
        }
    }

    /// file_path NULL berarti track dikenal tapi audionya belum ada di disk.
    /// Kolom turunan is_offline di v_tracks yang membedakan.
    @Test("v_tracks membedakan track offline dan yang belum diunduh")
    func viewReportsOfflineStatus() throws {
        let dbQueue = try Self.makeDatabase()
        try dbQueue.write { db in
            try db.execute(sql: """
                INSERT INTO tracks (id, title, sort_title, file_path)
                VALUES (1, 'Ada di disk', 'ada di disk', '/Music/a.flac');
                INSERT INTO tracks (id, title, sort_title, file_path)
                VALUES (2, 'Belum diunduh', 'belum diunduh', NULL);
                """)
            #expect(try Int.fetchOne(db, sql: "SELECT is_offline FROM v_tracks WHERE id = 1") == 1)
            #expect(try Int.fetchOne(db, sql: "SELECT is_offline FROM v_tracks WHERE id = 2") == 0)
        }
    }
}
