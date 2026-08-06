import Foundation

/// Akses folder yang bertahan setelah aplikasi ditutup.
///
/// Menyimpan path saja tidak cukup di aplikasi yang disandbox. Path adalah
/// sekadar teks; izin untuk membacanya diberikan sistem lewat panel pemilih
/// berkas, dan izin itu hilang begitu aplikasi berhenti. **Bookmark
/// security-scoped** menyimpan izinnya, bukan sekadar lokasinya.
///
/// Ini menyangkut kedua platform, bukan cuma iOS: aplikasi macOS yang disandbox
/// — syarat masuk Mac App Store — kehilangan akses ke folder musik pengguna
/// setiap kali dijalankan ulang, tanpa bookmark.
public enum SecurityScopedFolder {

    /// Opsi berbeda per platform, dan tidak bisa disamakan.
    ///
    /// macOS punya `.withSecurityScope`; iOS tidak mengenalnya sama sekali —
    /// di sana cakupan keamanan menempel pada URL yang diberikan pemilih berkas,
    /// dan bookmark biasa sudah membawanya.
    public static func makeBookmark(for url: URL) throws -> Data {
        #if os(macOS)
        try url.bookmarkData(options: [.withSecurityScope])
        #else
        try url.bookmarkData()
        #endif
    }

    public struct Resolved: Sendable {
        public let url: URL
        /// `true` kalau berkasnya pindah atau sistemnya berubah. Bookmark masih
        /// bisa dipakai, tapi sebaiknya dibuat ulang dan disimpan lagi.
        public let isStale: Bool
    }

    public static func resolve(_ bookmark: Data) throws -> Resolved {
        var isStale = false

        #if os(macOS)
        let url = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            bookmarkDataIsStale: &isStale
        )
        #else
        let url = try URL(
            resolvingBookmarkData: bookmark,
            bookmarkDataIsStale: &isStale
        )
        #endif

        // Dikanonikkan lewat fungsi yang sama dengan path folder lain.
        //
        // Resolusi bookmark mengembalikan bentuk path yang **berbeda** dari yang
        // dipakai saat membuatnya — `/private/var/...` versus `/var/...` di
        // macOS. Tanpa dikanonikkan, path hasil bookmark tidak akan cocok dengan
        // baris `library_folders` maupun dengan `tracks.file_path`, dan
        // pemindaian inkremental berhenti mengenali berkasnya. Ini kelas bug
        // yang sama dengan yang pernah ditemukan pada penelusuran folder.
        return Resolved(
            url: URL(fileURLWithPath: FolderStore.normalize(url.path), isDirectory: true),
            isStale: isStale
        )
    }

    /// Menjalankan `body` dengan akses folder terbuka, lalu menutupnya lagi.
    ///
    /// Akses **wajib** ditutup. Sistem membatasi jumlah sumber daya
    /// security-scoped yang boleh terbuka bersamaan; membiarkannya menggantung
    /// akhirnya membuat pembukaan berikutnya gagal tanpa pesan yang jelas.
    /// Karena itu antarmukanya berbentuk kurung, bukan sepasang fungsi
    /// buka/tutup yang bisa lupa dipasangkan.
    public static func withAccess<T>(
        to url: URL,
        perform body: () throws -> T
    ) rethrows -> T {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    public static func withAccess<T>(
        to url: URL,
        perform body: () async throws -> T
    ) async rethrows -> T {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        return try await body()
    }
}

// MARK: - Lokasi default per platform

public extension LibraryDatabase {

    /// Folder tempat berkas hasil unduhan disimpan.
    ///
    /// Berbeda per platform karena model berkasnya memang berbeda:
    ///
    /// - **macOS** punya `~/Music`, folder yang pengguna kenal dan kelola
    ///   sendiri, jadi unduhan ditaruh di sana.
    /// - **iOS** tidak punya padanannya. Yang paling dekat adalah folder
    ///   Documents milik aplikasi — selalu bisa diakses tanpa bookmark, dan
    ///   terlihat di aplikasi Files kalau `UIFileSharingEnabled` dinyalakan.
    static func defaultDownloadFolder(fileManager: FileManager = .default) throws -> URL {
        #if os(macOS)
        let base = try fileManager.url(
            for: .musicDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return base.appendingPathComponent("OffMusic", isDirectory: true)
        #else
        let base = try fileManager.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return base.appendingPathComponent("Musik", isDirectory: true)
        #endif
    }
}
