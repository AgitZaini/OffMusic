import Foundation
import Testing
import LibraryKit
@testable import OffMusic

@Suite("SoundCloud dan impor berkas lokal")
struct DiscoveryTests {
    @Test("Pencarian mengodekan judul sebagai satu parameter")
    func search() throws {
        let title = "R&B + Kōta #1? x=y"
        let url = try SoundCloudLink.destination(for: "  \(title)\n")
        #expect(url.host == "soundcloud.com")
        #expect(url.path == "/search/sounds")
        #expect(url.absoluteString.contains("%2B"))
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [
            URLQueryItem(name: "q", value: title)
        ])
        #expect(try SoundCloudLink.destination(for: " ").absoluteString == "https://soundcloud.com")
    }

    @Test("Buka tautan lagu dan tautan bagikan resmi")
    func links() throws {
        for link in ["soundcloud.com/artis/lagu", "on.soundcloud.com/contoh",
                     "www.soundcloud.com/artis/lagu?si=abc", "m.soundcloud.com/artis/lagu"] {
            let https = "https://" + link
            #expect(try SoundCloudLink.destination(for: link).absoluteString == https)
            #expect(try SoundCloudLink.destination(for: https).absoluteString == https)
        }
    }

    @Test("Tautan eksternal dan skema selain HTTPS ditolak", arguments: [
        "https://soundcloud.com.example.net/a", "https://example.org/lagu",
        "http://soundcloud.com/a", "file:///tmp/lagu", "https://soundcloud.com@evil.example/a",
        "https://evil.example@soundcloud.com/lagu", "https://soundcloud.com:8000/file", "//example.com"
    ])
    func reject(_ text: String) {
        #expect(throws: SoundCloudLink.InvalidLink.self) {
            try SoundCloudLink.destination(for: text)
        }
    }

    @Test("Album mengikuti urutan pilihan dan pemutaran hanya memakai lagu di disk")
    @MainActor
    func libraryPresentation() async throws {
        let environment = AppEnvironment(inMemory: true)
        let library = LibraryViewModel(environment: environment)
        try await environment.library.upsertTracks([
            TrackDraft(title: "Awan", artistName: "Zara", albumTitle: "Asa", year: 2023,
                       filePath: "/musik/awan.flac"),
            TrackDraft(title: "Hujan", artistName: "Zara", albumTitle: "Asa", filePath: nil),
            TrackDraft(title: "Pagi", artistName: "Biru", albumTitle: "Senja", year: 2025,
                       filePath: "/musik/pagi.mp3"),
            TrackDraft(title: "Single", filePath: "/musik/single.mp3")
        ])
        await library.load()
        #expect(library.albums.map(\.title) == ["Asa", "Senja"])
        #expect(library.counts.total == 4)
        #expect(library.counts.offline == 3)
        let album = try #require(library.albums.first)
        #expect(await library.playableTracks(in: album).map(\.title) == ["Awan"])
        #expect(await library.playableTracks().count == 3)
        library.order = .artist
        #expect(library.albums.first?.artistName == "Biru")
        library.order = .title
        #expect(library.albums.first?.title == "Asa")
        library.order = .newest
        #expect(library.albums.first?.year == 2025)
    }

    @Test("Kredit tetap utuh dan halaman Internet Archive bisa dibuka")
    @MainActor
    func credit() {
        let url = "https://archive.org/details/album"
        let text = "Laras — “Pagi” (CC-BY-4.0). Sumber: " + url
        let credit = PlayerViewModel.credit(text)
        #expect(String(credit.characters) == text)
        #expect(credit.runs.last?.link?.absoluteString == url)
        #expect(PlayerViewModel.credit("[Artis](https://example.net)").link == nil)
    }

    @Test("Impor tidak menimpa berkas, menggandakan salinan, atau mengindeks audio rusak")
    func importAudio() async throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let input = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Packages/LibraryKit/Tests/LibraryKitTests/Fixtures")
        let original = input.appendingPathComponent("bertag.flac")
        let another = folder.appendingPathComponent("bertag.flac")
        try files.copyItem(at: input.appendingPathComponent("tanpatag.flac"), to: another)
        let library = folder.appendingPathComponent("OffMusic")
        let output = library.appendingPathComponent("Impor")
        let importer = LocalAudioImporter(destination: output, libraryFolders: [library])
        let result = await importer.importFiles([
            original, another, another, input.appendingPathComponent("rusak.mp3"),
            input.appendingPathComponent("bertag.mp3")
        ])
        #expect(result.added == 3)
        #expect(result.existing == 1)
        #expect(result.failures.count == 1)
        let first = output.appendingPathComponent("bertag.flac")
        #expect(files.contentsEqual(atPath: original.path, andPath: first.path))
        #expect(files.contentsEqual(atPath: another.path, andPath: output.appendingPathComponent("bertag (2).flac").path))
        #expect(await importer.importFiles([first]).existing == 1)
        #expect(try files.contentsOfDirectory(atPath: output.path).count == 3)

        let database = try LibraryDatabase.inMemory()
        let store = LibraryStore(database: database)
        let scanner = LibraryScanner(store: store, folders: FolderStore(database: database))
        #expect(try await scanner.scan(folder: library).added == 3)
        #expect(try await scanner.scan(folder: library).skipped == 3)
        let tracks = try await store.allTracks()
        #expect(tracks.allSatisfy { $0.isOffline && $0.source == "local" })
        #expect(try await store.search("bertag").contains { $0.albumID == nil })
        try await store.upsertTrack(TrackDraft(title: "Belum diunduh", filePath: nil))
        let counts = try await store.trackCounts()
        #expect(counts.total == 4)
        #expect(counts.offline == 3)
    }
}
