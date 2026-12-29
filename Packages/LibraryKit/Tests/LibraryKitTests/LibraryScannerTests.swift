import Foundation
import Testing
import GRDB
@testable import LibraryKit

@Suite("Pemindaian perpustakaan")
struct LibraryScannerTests {

    // MARK: - Perkakas

    /// Folder sementara yang dibersihkan sendiri setelah uji selesai.
    final class TempFolder {
        let url: URL
        init() throws {
            url = FileManager.default.temporaryDirectory
                .appendingPathComponent("OffMusicUji-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        deinit { try? FileManager.default.removeItem(at: url) }

        @discardableResult
        func copyFixture(_ name: String, to relativePath: String) throws -> URL {
            let destination = url.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try FileManager.default.copyItem(at: try AudioFixture.url(name), to: destination)
            return destination
        }

        @discardableResult
        func write(_ contents: String, to relativePath: String) throws -> URL {
            let destination = url.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(contents.utf8).write(to: destination)
            return destination
        }
    }

    private struct Harness {
        let store: LibraryStore
        let folders: FolderStore
        let scanner: LibraryScanner
    }

    private func makeHarness(artworkIn directory: URL? = nil) throws -> Harness {
        let database = try LibraryDatabase.inMemory()
        let store = LibraryStore(database: database)
        let folders = FolderStore(database: database)
        return Harness(
            store: store,
            folders: folders,
            scanner: LibraryScanner(
                store: store,
                folders: folders,
                artwork: directory.map { ArtworkCache(directory: $0) }
            )
        )
    }

    // MARK: - Pemindaian dasar

    @Test("berkas audio ditemukan, berkas lain diabaikan")
    func findsAudioIgnoresRest() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "Album/01.flac")
        try temp.copyFixture("bertag.mp3", to: "Album/02.mp3")
        try temp.write("catatan", to: "Album/catatan.txt")
        try temp.write("sampul", to: "Album/cover.jpg")

        let harness = try makeHarness()
        let result = try await harness.scanner.scan(folder: temp.url)

        #expect(result.added == 2)
        #expect(result.failed == 0)
        #expect(try await harness.store.allTracks().count == 2)
    }

    @Test("folder bersarang ikut ditelusuri")
    func walksNestedFolders() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "A/B/C/dalam.flac")
        try temp.copyFixture("bertag.flac", to: "luar.flac")

        let harness = try makeHarness()
        #expect(try await harness.scanner.scan(folder: temp.url).added == 2)
    }

    @Test("berkas tersembunyi dilewati")
    func skipsHiddenFiles() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "biasa.flac")
        try temp.copyFixture("bertag.flac", to: ".tersembunyi.flac")

        let harness = try makeHarness()
        #expect(try await harness.scanner.scan(folder: temp.url).added == 1)
    }

    /// Satu berkas rusak tidak boleh menggagalkan seluruh pemindaian.
    @Test("berkas rusak dilaporkan tapi pemindaian tetap jalan")
    func corruptFileDoesNotAbortScan() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "bagus.flac")
        try temp.copyFixture("rusak.mp3", to: "rusak.mp3")

        let harness = try makeHarness()
        let result = try await harness.scanner.scan(folder: temp.url)

        // Berkas rusak tetap masuk perpustakaan dengan judul dari nama berkas;
        // yang penting pemindaiannya tidak berhenti.
        #expect(result.added == 2)
        #expect(try await harness.store.allTracks().count == 2)
    }

    // MARK: - Inkremental

    /// Inilah alasan pemindaian ulang perpustakaan 50.000 track bisa selesai
    /// dalam hitungan detik.
    @Test("pemindaian kedua melewati semua berkas yang tidak berubah")
    func secondScanSkipsUnchangedFiles() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "01.flac")
        try temp.copyFixture("bertag.mp3", to: "02.mp3")

        let harness = try makeHarness()
        let pertama = try await harness.scanner.scan(folder: temp.url)
        #expect(pertama.added == 2)
        #expect(pertama.skipped == 0)

        let kedua = try await harness.scanner.scan(folder: temp.url)
        #expect(kedua.skipped == 2)
        #expect(kedua.added == 0)
        #expect(kedua.updated == 0)
    }

    @Test("berkas yang mtime-nya berubah dibaca ulang")
    func changedFileIsReread() async throws {
        let temp = try TempFolder()
        let file = try temp.copyFixture("bertag.flac", to: "01.flac")

        let harness = try makeHarness()
        try await harness.scanner.scan(folder: temp.url)

        // Majukan mtime satu jam — nilainya harus benar-benar berbeda, karena
        // pembandingnya detik bulat.
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(3600)], ofItemAtPath: file.path
        )

        let ulang = try await harness.scanner.scan(folder: temp.url)
        #expect(ulang.updated == 1)
        #expect(ulang.skipped == 0)
        #expect(try await harness.store.allTracks().count == 1, "berkas yang sama terduplikasi")
    }

    // MARK: - Berkas yang hilang

    @Test("track lokal yang berkasnya hilang ikut dihapus")
    func prunesDeletedLocalFiles() async throws {
        let temp = try TempFolder()
        let file = try temp.copyFixture("bertag.flac", to: "01.flac")
        try temp.copyFixture("bertag.mp3", to: "02.mp3")

        let harness = try makeHarness()
        try await harness.scanner.scan(folder: temp.url)
        #expect(try await harness.store.allTracks().count == 2)

        try FileManager.default.removeItem(at: file)
        let ulang = try await harness.scanner.scan(folder: temp.url)

        #expect(ulang.removed == 1)
        #expect(try await harness.store.allTracks().count == 1)
    }

    /// Track hasil unduhan tidak dihapus barisnya — hanya `file_path`-nya
    /// dilupakan, supaya bisa diunduh ulang tanpa kehilangan riwayat putar,
    /// status favorit, dan atribusi lisensinya.
    @Test("track hasil unduhan yang berkasnya hilang dipertahankan sebagai belum-diunduh")
    func keepsDownloadedTrackRowWhenFileVanishes() async throws {
        let temp = try TempFolder()
        let file = try temp.copyFixture("bertag.flac", to: "01.flac")

        let harness = try makeHarness()
        let id = try await harness.store.upsertTrack(TrackDraft(
            title: "Bertha",
            filePath: file.path,
            source: "archive_org",
            sourceID: "gd1977",
            sourceFile: "d1t01.flac",
            license: "etree-taper",
            attribution: "Grateful Dead — Cornell 77"
        ))

        try FileManager.default.removeItem(at: file)
        let result = try await harness.scanner.scan(folder: temp.url)

        #expect(result.removed == 1)
        let track = try #require(try await harness.store.track(id: id))
        #expect(track.filePath == nil)
        #expect(!track.isOffline)
        // Atribusi wajib ikut selamat — lisensinya masih mensyaratkannya.
        #expect(track.attribution == "Grateful Dead — Cornell 77")
    }

    /// Internet Archive menyajikan audio sebagai `.mp4` juga, dan `ArchiveKit`
    /// memang mengunduhnya, sementara pemindai sengaja tidak mengindeks video.
    /// Berkas yang tidak ditelusuri bukan berarti hilang.
    @Test("unduhan .mp4 yang masih ada di disk tidak dianggap hilang")
    func keepsDownloadedFileOutsideScannedExtensions() async throws {
        let temp = try TempFolder()
        let file = try temp.write("isi tiruan", to: "Konser/lagu.ia.mp4")

        let harness = try makeHarness()
        let id = try await harness.store.upsertTrack(TrackDraft(
            title: "Game Over",
            filePath: file.path,
            source: "archive_org",
            sourceID: "A7X-2025-08-31",
            sourceFile: "lagu.ia.mp4"
        ))

        let result = try await harness.scanner.scan(folder: temp.url)

        #expect(result.removed == 0)
        let track = try #require(try await harness.store.track(id: id))
        #expect(track.filePath == file.path)
    }

    @Test("folder lain tidak ikut terpangkas")
    func pruningIsScopedToScannedFolder() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "A/satu.flac")
        try temp.copyFixture("bertag.mp3", to: "B/dua.mp3")

        let harness = try makeHarness()
        try await harness.scanner.scan(folder: temp.url.appendingPathComponent("A"))
        try await harness.scanner.scan(folder: temp.url.appendingPathComponent("B"))
        #expect(try await harness.store.allTracks().count == 2)

        // Memindai ulang A saja tidak boleh menyentuh track di B.
        try await harness.scanner.scan(folder: temp.url.appendingPathComponent("A"))
        #expect(try await harness.store.allTracks().count == 2)
    }

    // MARK: - Sampul

    @Test("cover.jpg di folder album di-cache ke disk")
    func cachesFolderArtwork() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "Album/01.flac")
        // JPEG minimal — cukup untuk membuktikan jalur cache-nya.
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + Array(repeating: 0x00, count: 128) + [0xFF, 0xD9])
        try jpeg.write(to: temp.url.appendingPathComponent("Album/cover.jpg"))

        let cacheDir = temp.url.appendingPathComponent("cache")
        let harness = try makeHarness(artworkIn: cacheDir)
        let result = try await harness.scanner.scan(folder: temp.url)

        #expect(result.artworkCached == 1)

        let album = try #require(try await harness.store.albums().first)
        let path = try #require(album.artworkPath)
        #expect(FileManager.default.fileExists(atPath: path))
        // Disimpan sebagai berkas, bukan BLOB.
        #expect(path.hasPrefix(cacheDir.path))
    }

    @Test("sampul yang sama tidak ditulis dua kali")
    func identicalArtworkSharesOneFile() async throws {
        let temp = try TempFolder()
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + Array(repeating: 0x11, count: 64) + [0xFF, 0xD9])
        for album in ["A", "B"] {
            try temp.copyFixture("bertag.flac", to: "\(album)/01.flac")
            try jpeg.write(to: temp.url.appendingPathComponent("\(album)/cover.jpg"))
        }

        let cacheDir = temp.url.appendingPathComponent("cache")
        let harness = try makeHarness(artworkIn: cacheDir)
        try await harness.scanner.scan(folder: temp.url)

        // Nama berkas cache berasal dari hash isinya, jadi keduanya menunjuk
        // ke berkas yang sama.
        let cached = try FileManager.default.contentsOfDirectory(atPath: cacheDir.path)
        #expect(cached.count == 1, "sampul identik ditulis \(cached.count) kali")
    }

    // MARK: - Folder terdaftar

    @Test("memindai seluruh folder yang terdaftar")
    func scansAllRegisteredFolders() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "A/satu.flac")
        try temp.copyFixture("bertag.mp3", to: "B/dua.mp3")

        let harness = try makeHarness()
        try await harness.folders.add(path: temp.url.appendingPathComponent("A").path)
        try await harness.folders.add(path: temp.url.appendingPathComponent("B").path)

        let result = try await harness.scanner.scanAllFolders()
        #expect(result.added == 2)
    }

    @Test("waktu pemindaian terakhir dicatat")
    func recordsLastScanTime() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "01.flac")

        let harness = try makeHarness()
        try await harness.folders.add(path: temp.url.path)
        #expect(try await harness.folders.all().first?.lastScanAt == nil)

        try await harness.scanner.scan(folder: temp.url)
        #expect(try await harness.folders.all().first?.lastScanAt != nil)
    }

    @Test("track hasil pindai langsung bisa dicari")
    func scannedTracksAreSearchable() async throws {
        let temp = try TempFolder()
        try temp.copyFixture("bertag.flac", to: "01.flac")

        let harness = try makeHarness()
        try await harness.scanner.scan(folder: temp.url)

        #expect(try await harness.store.search("bertha").count == 1)
        #expect(try await harness.store.search("grateful").count == 1)
    }

    @Test("kemajuan dilaporkan selama pemindaian")
    func reportsProgress() async throws {
        let temp = try TempFolder()
        for index in 0..<3 {
            try temp.copyFixture("bertag.flac", to: "\(index).flac")
        }

        let harness = try makeHarness()
        let counter = Counter()
        try await harness.scanner.scan(folder: temp.url) { _ in counter.increment() }
        #expect(counter.value > 0)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func increment() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }
}

@Suite("Folder perpustakaan")
struct FolderStoreTests {

    private func makeStore() throws -> FolderStore {
        FolderStore(database: try LibraryDatabase.inMemory())
    }

    @Test("garis miring di akhir tidak membuat folder ganda")
    func normalisesTrailingSlash() async throws {
        let store = try makeStore()
        let a = try await store.add(path: "/Music/Koleksi")
        let b = try await store.add(path: "/Music/Koleksi/")

        #expect(a == b)
        #expect(try await store.all().count == 1)
    }

    @Test("folder bisa dihapus")
    func removesFolder() async throws {
        let store = try makeStore()
        try await store.add(path: "/Music/Koleksi")
        try await store.remove(path: "/Music/Koleksi/")
        #expect(try await store.all().isEmpty)
    }
}
