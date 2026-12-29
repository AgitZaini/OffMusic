import Foundation
import GRDB

extension LibraryDatabase {

    /// Semua kolom yang menyimpan path absolut ke dalam wadah aplikasi.
    private static let containerPathColumns = [
        (table: "tracks", column: "file_path"),
        (table: "albums", column: "artwork_path"),
        (table: "playlists", column: "artwork_path"),
        (table: "library_folders", column: "path"),
        (table: "downloads", column: "dest_path"),
        (table: "downloads", column: "temp_path")
    ]

    /// Menyesuaikan path tersimpan setelah aplikasi pindah wadah.
    ///
    /// iOS memberi wadah data baru setiap kali aplikasi dipasang ulang: isinya
    /// utuh, tapi UUID di path-nya berganti. Tanpa penyesuaian ini pemindaian
    /// berikutnya menganggap semua unduhan hilang, lalu menemukan berkas yang
    /// sama sebagai track lokal baru — tanpa lisensi, atribusi, dan favoritnya.
    ///
    /// Wadah lama dikenali dari folder unduhan: satu-satunya folder yang
    /// didaftarkan tanpa bookmark, dan posisinya relatif terhadap wadah selalu
    /// sama. Harus dipanggil sebelum pemindaian pertama. Tidak berbuat apa-apa
    /// kalau wadahnya tidak berubah, jadi aman dipanggil setiap aplikasi mulai.
    public func relocateContainer(home: String, downloadFolder: URL) throws {
        let home = FolderStore.normalize(home)
        let current = FolderStore.normalize(downloadFolder.path)
        guard current.hasPrefix(home + "/") else { return }
        let relative = String(current.dropFirst(home.count))

        try writer.write { db in
            let folders = try String.fetchAll(
                db, sql: "SELECT path FROM library_folders WHERE bookmark IS NULL"
            )
            for folder in folders where folder != current && folder.hasSuffix(relative) {
                guard !FileManager.default.fileExists(atPath: folder) else { continue }

                let oldHome = String(folder.dropLast(relative.count)) + "/"
                for (table, column) in Self.containerPathColumns {
                    // `substr`, bukan `LIKE`: UUID dan nama folder boleh
                    // mengandung `_`, yang di `LIKE` berarti wildcard.
                    try db.execute(sql: """
                        UPDATE OR IGNORE \(table)
                        SET \(column) = ?2 || substr(\(column), length(?1) + 1)
                        WHERE substr(\(column), 1, length(?1)) = ?1
                        """, arguments: [oldHome, home + "/"])
                }
                // Tertinggal kalau folder wadah baru sudah terdaftar duluan.
                try db.execute(
                    sql: "DELETE FROM library_folders WHERE path = ?", arguments: [folder]
                )
            }
        }
    }
}
