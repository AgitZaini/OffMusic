import Foundation
import Testing
import GRDB
@testable import LibraryKit

/// `schema.sql` dipakai untuk instalasi baru, `Migrations.v1` dipakai saat
/// aplikasi berjalan. Kalau keduanya melenceng, database pengguna lama dan baru
/// diam-diam jadi berbeda — dan itu tidak akan ketahuan sampai ada query yang
/// gagal hanya di salah satu sisi.
///
/// Ini risiko yang tercatat di `RENCANA.md`; uji di bawah adalah penangkalnya.
@Suite("Migrasi")
struct MigrationTests {

    /// Objek skema, dinormalkan supaya perbedaan spasi tidak dianggap beda.
    struct SchemaObject: Hashable, Comparable, CustomStringConvertible {
        let type: String
        let name: String
        let sql: String

        var description: String { "\(type) \(name)" }

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.type, lhs.name) < (rhs.type, rhs.name)
        }
    }

    static func schemaObjects(of db: Database) throws -> [SchemaObject] {
        try Row.fetchAll(db, sql: """
            SELECT type, name, COALESCE(sql, '') AS sql FROM sqlite_master
            WHERE name NOT LIKE 'sqlite_%'
              AND name NOT LIKE 'grdb_%'
              -- tabel bayangan milik FTS5, dibuat otomatis
              AND name NOT LIKE 'tracks_fts_%'
              -- Teks CREATE TABLE dibandingkan lewat PRAGMA table_info di uji
              -- lain: ALTER TABLE ADD COLUMN mengubah teksnya tanpa mengubah
              -- strukturnya. Index, view, dan trigger tidak tersentuh ALTER,
              -- jadi teksnya masih perbandingan yang sah.
              AND type <> 'table'
            ORDER BY type, name
            """)
        .map { row in
            let sql = (row["sql"] as String)
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return SchemaObject(type: row["type"], name: row["name"], sql: sql)
        }
    }

    /// Kolom tiap tabel, apa adanya menurut SQLite.
    ///
    /// Dibandingkan lewat `PRAGMA table_info`, bukan teks `CREATE TABLE`, karena
    /// migrasi memakai `ALTER TABLE ADD COLUMN`: SQLite menyambungkan kolom baru
    /// ke ujung teks DDL yang tersimpan, sehingga teksnya **selalu** berbeda dari
    /// `schema.sql` yang ditulis tangan meski strukturnya identik. Yang penting
    /// nama, tipe, NOT NULL, nilai default, dan urutan kolomnya sama.
    static func columns(of db: Database) throws -> [String: [String]] {
        let tables = try String.fetchAll(db, sql: """
            SELECT name FROM sqlite_master
            WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
              AND name NOT LIKE 'grdb_%' AND name NOT LIKE 'tracks_fts%'
            ORDER BY name
            """)

        var result: [String: [String]] = [:]
        for table in tables {
            result[table] = try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))")
                .map { row in
                    let name = row["name"] as String
                    let type = row["type"] as String? ?? ""
                    let notNull = (row["notnull"] as Int? ?? 0) != 0 ? " NOT NULL" : ""
                    let def = (row["dflt_value"] as String?).map { " DEFAULT \($0)" } ?? ""
                    let pk = (row["pk"] as Int? ?? 0) != 0 ? " PK" : ""
                    return "\(name) \(type)\(notNull)\(def)\(pk)"
                }
        }
        return result
    }

    @Test("migrasi menghasilkan kolom yang sama persis dengan schema.sql")
    func migrationColumnsMatchSchemaFile() throws {
        let migrated = try LibraryDatabase.inMemory()
        let fromMigration = try migrated.writer.read(Self.columns)

        let fresh = try DatabaseQueue()
        try fresh.writeWithoutTransaction { db in
            try db.execute(sql: SchemaTests.schemaSQL)
        }
        let fromFile = try fresh.read(Self.columns)

        #expect(Set(fromMigration.keys) == Set(fromFile.keys), "daftar tabelnya berbeda")

        for (table, columns) in fromMigration {
            guard let counterpart = fromFile[table] else { continue }
            #expect(columns == counterpart, """
                kolom tabel \(table) berbeda
                  migrasi   : \(columns)
                  schema.sql: \(counterpart)
                """)
        }
    }

    @Test("migrasi menghasilkan index, view, dan trigger yang sama dengan schema.sql")
    func migrationMatchesSchemaFile() throws {
        // Jalur yang dipakai aplikasi saat berjalan.
        let migrated = try LibraryDatabase.inMemory()
        let fromMigration = try migrated.writer.read(Self.schemaObjects)

        // Jalur untuk instalasi baru, langsung dari berkas.
        let fresh = try DatabaseQueue()
        try fresh.writeWithoutTransaction { db in
            try db.execute(sql: SchemaTests.schemaSQL)
        }
        let fromFile = try fresh.read(Self.schemaObjects)

        // Dibandingkan per objek supaya pesan gagalnya menunjuk objek mana yang
        // berbeda, bukan cuma "dua skema tidak sama".
        let namesInMigration = Set(fromMigration.map(\.description))
        let namesInFile = Set(fromFile.map(\.description))

        #expect(
            namesInMigration == namesInFile,
            """
            hanya ada di migrasi: \(namesInMigration.subtracting(namesInFile).sorted())
            hanya ada di schema.sql: \(namesInFile.subtracting(namesInMigration).sorted())
            """
        )

        let byName = Dictionary(uniqueKeysWithValues: fromFile.map { ($0.description, $0) })
        for object in fromMigration {
            guard let counterpart = byName[object.description] else { continue }
            #expect(object.sql == counterpart.sql, "definisi berbeda untuk \(object.description)")
        }
    }

    @Test("migrasi bisa dijalankan dua kali tanpa efek samping")
    func migrationIsIdempotent() throws {
        let database = try LibraryDatabase.inMemory()
        let before = try database.writer.read(Self.schemaObjects)

        try Migrations.makeMigrator().migrate(database.writer)

        let after = try database.writer.read(Self.schemaObjects)
        #expect(before == after)
    }

    @Test("v1 tercatat sebagai migrasi yang sudah diterapkan")
    func recordsAppliedMigration() throws {
        let database = try LibraryDatabase.inMemory()
        let applied = try database.writer.read { db in
            try Migrations.makeMigrator().appliedMigrations(db)
        }
        #expect(applied.contains("v1"))
    }

    /// PRAGMA adalah setelan koneksi, bukan bagian skema — kalau ikut masuk
    /// migrasi, ia hanya jalan sekali seumur hidup database dan koneksi
    /// berikutnya kehilangan setelannya.
    @Test("PRAGMA tidak ikut ke dalam migrasi")
    func pragmasStayOutOfMigration() {
        // Komentar dibuang dulu: `schema.sql` menyebut PRAGMA di beberapa
        // penjelasan, dan yang dilarang di sini adalah statement-nya.
        let statements = Migrations.v1
            .split(separator: "\n")
            .map { line -> Substring in
                guard let commentStart = line.range(of: "--") else { return line }
                return line[line.startIndex..<commentStart.lowerBound]
            }
            .map { $0.trimmingCharacters(in: .whitespaces) }

        let pragmaLines = statements.filter { $0.uppercased().hasPrefix("PRAGMA ") }
        #expect(pragmaLines.isEmpty, "PRAGMA bocor ke migrasi: \(pragmaLines)")
    }

    @Test("foreign key menyala pada koneksi yang dibuka lewat konfigurasi")
    func foreignKeysAreOn() throws {
        let database = try LibraryDatabase.inMemory()
        let enabled = try database.writer.read { db in
            try Bool.fetchOne(db, sql: "PRAGMA foreign_keys")
        }
        #expect(enabled == true)
    }
}
