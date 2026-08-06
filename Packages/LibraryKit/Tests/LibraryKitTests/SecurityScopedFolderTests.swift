import Foundation
import Testing
import GRDB
@testable import LibraryKit

/// Bookmark security-scoped adalah dasar akses berkas di aplikasi yang
/// disandbox — macOS App Store maupun iOS. Uji ini berjalan di **kedua**
/// platform: API-nya berbeda, tapi perilakunya harus sama.
@Suite("Akses folder tersimpan")
struct SecurityScopedFolderTests {

    @Test("bookmark bisa dibuat lalu diresolusi kembali ke folder yang sama")
    func roundTripsBookmark() throws {
        let temp = try LibraryScannerTests.TempFolder()

        let bookmark = try SecurityScopedFolder.makeBookmark(for: temp.url)
        #expect(!bookmark.isEmpty)

        let resolved = try SecurityScopedFolder.resolve(bookmark)
        #expect(!resolved.isStale)
        #expect(resolved.url.path == FolderStore.normalize(temp.url.path))
    }

    /// Resolusi bookmark mengembalikan bentuk path yang berbeda dari yang
    /// dipakai saat membuatnya — `/private/var/...` versus `/var/...` di macOS.
    /// Tanpa dikanonikkan, path hasil bookmark tidak akan cocok dengan baris
    /// `library_folders` maupun dengan `tracks.file_path`.
    @Test("path hasil resolusi sudah kanonik")
    func resolvedPathIsCanonical() throws {
        let temp = try LibraryScannerTests.TempFolder()
        let bookmark = try SecurityScopedFolder.makeBookmark(for: temp.url)
        let resolved = try SecurityScopedFolder.resolve(bookmark)

        // Kanonikalisasi bersifat idempoten: melewatkannya lagi tidak mengubah.
        #expect(FolderStore.normalize(resolved.url.path) == resolved.url.path)
    }

    @Test("akses dibuka lalu ditutup lagi setelah blok selesai")
    func bracketsAccess() throws {
        let temp = try LibraryScannerTests.TempFolder()
        try Data("x".utf8).write(to: temp.url.appendingPathComponent("uji.txt"))

        let isi = try SecurityScopedFolder.withAccess(to: temp.url) {
            try FileManager.default.contentsOfDirectory(atPath: temp.url.path)
        }
        #expect(isi.contains("uji.txt"))
    }

    @Test("akses tetap ditutup meski bloknya melempar")
    func closesAccessOnThrow() throws {
        let temp = try LibraryScannerTests.TempFolder()
        struct Gagal: Error {}

        #expect(throws: Gagal.self) {
            try SecurityScopedFolder.withAccess(to: temp.url) { throw Gagal() }
        }
        // Masih bisa dibuka lagi setelahnya — bukti tidak ada yang menggantung.
        let ok = SecurityScopedFolder.withAccess(to: temp.url) { true }
        #expect(ok)
    }

    @Test("bookmark rusak ditolak, bukan menghasilkan URL ngawur")
    func rejectsCorruptBookmark() {
        #expect(throws: (any Error).self) {
            try SecurityScopedFolder.resolve(Data("bukan bookmark".utf8))
        }
    }

    @Test("folder unduhan default ada dan bisa dibuat")
    func defaultDownloadFolderIsUsable() throws {
        let url = try LibraryDatabase.defaultDownloadFolder()
        #expect(!url.path.isEmpty)
        // Di iOS ini di dalam Documents; di macOS di dalam ~/Music.
        #if os(macOS)
        #expect(url.path.contains("Music"))
        #else
        #expect(url.path.contains("Documents"))
        #endif
    }
}

@Suite("Folder dengan bookmark", .serialized)
struct FolderBookmarkTests {

    private func makeStore() throws -> FolderStore {
        FolderStore(database: try LibraryDatabase.inMemory())
    }

    @Test("bookmark tersimpan dan terbaca kembali")
    func storesBookmark() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let store = try makeStore()

        try await store.add(url: temp.url)

        let folder = try #require(try await store.all().first)
        #expect(folder.bookmark != nil, "bookmark tidak tersimpan")
        #expect(folder.path == FolderStore.normalize(temp.url.path))
    }

    /// Inti fiturnya: URL yang dipakai berasal dari bookmark, karena bookmark
    /// yang membawa izinnya — bukan path, yang cuma teks.
    @Test("URL folder diresolusi lewat bookmark")
    func resolvesThroughBookmark() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let store = try makeStore()
        try await store.add(url: temp.url)

        let folder = try #require(try await store.all().first)
        let (url, isStale) = folder.resolvedURL()

        #expect(!isStale)
        #expect(url.path == FolderStore.normalize(temp.url.path))
    }

    @Test("folder tanpa bookmark tetap bisa dipakai lewat path")
    func fallsBackToPath() async throws {
        let store = try makeStore()
        try await store.add(path: "/Music/Koleksi")

        let folder = try #require(try await store.all().first)
        #expect(folder.bookmark == nil)
        #expect(folder.resolvedURL().url.path == "/Music/Koleksi")
    }

    @Test("menambahkan ulang folder yang sama memperbarui bookmark-nya")
    func refreshesBookmarkOnReAdd() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let store = try makeStore()

        try await store.add(path: temp.url.path)
        #expect(try await store.all().first?.bookmark == nil)

        try await store.add(url: temp.url)
        #expect(try await store.all().first?.bookmark != nil)
        #expect(try await store.all().count == 1, "folder yang sama terduplikasi")
    }

    /// Bookmark yang nil tidak boleh menghapus yang sudah tersimpan — kalau
    /// tidak, pemindaian rutin yang memanggil `add(path:)` akan membuang izin
    /// yang susah payah didapat dari pengguna.
    @Test("menambahkan tanpa bookmark tidak menghapus yang sudah ada")
    func nilBookmarkDoesNotClearStored() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let store = try makeStore()

        try await store.add(url: temp.url)
        let stored = try #require(try await store.all().first?.bookmark)

        try await store.add(path: temp.url.path)
        #expect(try await store.all().first?.bookmark == stored)
    }

    @Test("pemindaian jalan lewat folder yang dibookmark")
    func scanWorksThroughBookmark() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        try temp.copyFixture("bertag.flac", to: "Album/01.flac")

        let database = try LibraryDatabase.inMemory()
        let library = LibraryStore(database: database)
        let folders = FolderStore(database: database)
        let scanner = LibraryScanner(store: library, folders: folders)

        try await folders.add(url: temp.url)
        let result = try await scanner.scanAllFolders()

        #expect(result.added == 1)
        #expect(try await library.allTracks().count == 1)
    }
}
