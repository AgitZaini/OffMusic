import Foundation
import Testing
import GRDB
@testable import LibraryKit

@Suite("Penyimpanan track")
struct LibraryStoreTests {

    private func makeStore() throws -> LibraryStore {
        LibraryStore(database: try LibraryDatabase.inMemory())
    }

    // MARK: - Round-trip

    @Test("track lokal tersimpan dan terbaca utuh lewat v_tracks")
    func roundTripsLocalTrack() async throws {
        let store = try makeStore()

        let id = try await store.upsertTrack(TrackDraft(
            title: "Bertha",
            artistName: "Grateful Dead",
            albumTitle: "Cornell 77",
            trackNo: 1,
            discNo: 1,
            durationMS: 351_400,
            year: 1977,
            genre: "rock",
            filePath: "/Music/bertha.flac",
            codec: "flac"
        ))

        let track = try #require(try await store.track(id: id))
        #expect(track.title == "Bertha")
        #expect(track.artistName == "Grateful Dead")
        #expect(track.albumTitle == "Cornell 77")
        #expect(track.trackNo == 1)
        #expect(track.durationMS == 351_400)
        #expect(track.filePath == "/Music/bertha.flac")
        #expect(track.isOffline)
    }

    /// `file_path` boleh NULL: track sudah dikenal tapi audionya belum ada di
    /// disk — hasil pencarian Internet Archive yang disimpan.
    @Test("track yang belum diunduh tersimpan dengan file_path NULL")
    func roundTripsUndownloadedTrack() async throws {
        let store = try makeStore()

        let id = try await store.upsertTrack(TrackDraft(
            title: "Scarlet Begonias",
            artistName: "Grateful Dead",
            albumTitle: "Cornell 77",
            filePath: nil,
            source: "archive_org",
            sourceID: "gd1977-05-08.sbd.hicks",
            sourceFile: "gd77-05-08d1t02.flac",
            license: "etree-taper",
            attribution: "Grateful Dead — Cornell 77"
        ))

        let track = try #require(try await store.track(id: id))
        #expect(track.filePath == nil)
        #expect(!track.isOffline)
        #expect(track.source == "archive_org")
        #expect(track.license == "etree-taper")
        #expect(track.attribution == "Grateful Dead — Cornell 77")
    }

    /// Setiap jalur pemutaran wajib memeriksa ini sebelum mencoba memutar.
    @Test("memutar track yang belum diunduh melempar error yang bisa dibaca")
    func playingUndownloadedTrackThrows() async throws {
        let store = try makeStore()
        let id = try await store.upsertTrack(TrackDraft(
            title: "Belum diunduh",
            source: "archive_org",
            sourceID: "abc"
        ))
        let track = try #require(try await store.track(id: id))

        #expect(throws: LibraryError.trackNotDownloaded(title: "Belum diunduh")) {
            try track.playableURL()
        }
    }

    @Test("berkas yang hilang dibedakan dari yang belum diunduh")
    func missingFileIsDistinctFromNotDownloaded() async throws {
        let store = try makeStore()
        let id = try await store.upsertTrack(TrackDraft(
            title: "Ada di database, hilang di disk",
            filePath: "/tidak/ada/berkas.flac"
        ))
        let track = try #require(try await store.track(id: id))

        #expect(throws: LibraryError.fileMissing(path: "/tidak/ada/berkas.flac")) {
            try track.playableURL()
        }
    }

    // MARK: - Identitas & pembaruan

    @Test("menyisipkan berkas yang sama dua kali memperbarui, bukan menduplikasi")
    func upsertByFilePathUpdates() async throws {
        let store = try makeStore()
        let first = try await store.upsertTrack(TrackDraft(
            title: "Judul lama", filePath: "/Music/a.flac"
        ))
        let second = try await store.upsertTrack(TrackDraft(
            title: "Judul baru", filePath: "/Music/a.flac"
        ))

        #expect(first == second)
        #expect(try await store.allTracks().count == 1)
        #expect(try await store.track(id: first)?.title == "Judul baru")
    }

    /// Track hasil pencarian yang belum diunduh tidak punya `file_path`, jadi
    /// identitasnya bersandar pada `(source, source_id, source_file)`.
    @Test("track Internet Archive dikenali lewat identitas sumbernya")
    func upsertBySourceIdentityUpdates() async throws {
        let store = try makeStore()
        let first = try await store.upsertTrack(TrackDraft(
            title: "Bertha", source: "archive_org",
            sourceID: "gd1977", sourceFile: "d1t01.flac"
        ))
        // Unduhan selesai: baris yang sama sekarang punya file_path.
        let second = try await store.upsertTrack(TrackDraft(
            title: "Bertha", filePath: "/Music/d1t01.flac",
            source: "archive_org", sourceID: "gd1977", sourceFile: "d1t01.flac"
        ))

        #expect(first == second)
        #expect(try await store.allTracks().count == 1)
        #expect(try await store.track(id: first)?.isOffline == true)
    }

    // MARK: - Indeks pencarian

    @Test("track yang baru disisipkan langsung bisa dicari")
    func newTrackIsSearchable() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(
            title: "Bertha", artistName: "Grateful Dead", albumTitle: "Cornell 77",
            filePath: "/Music/a.flac"
        ))

        #expect(try await store.search("bert").count == 1)     // prefix
        #expect(try await store.search("grateful").count == 1) // lewat artis
        #expect(try await store.search("cornell").count == 1)  // lewat album
        #expect(try await store.search("zzzz").isEmpty)
    }

    /// Tabel FTS bersifat contentless, jadi barisnya wajib diperbarui manual
    /// setiap kali judul berubah — kalau tidak, judul lama tetap bisa dicari.
    @Test("mengubah judul memperbarui indeks pencarian")
    func renamingTrackReindexes() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(title: "Judul Lama", filePath: "/Music/a.flac"))
        try await store.upsertTrack(TrackDraft(title: "Judul Baru", filePath: "/Music/a.flac"))

        #expect(try await store.search("lama").isEmpty)
        #expect(try await store.search("baru").count == 1)
    }

    /// Regresi untuk cacat A di `schema.sql`.
    @Test("menghapus track juga menghapusnya dari hasil pencarian")
    func deletingTrackRemovesItFromSearch() async throws {
        let store = try makeStore()
        let id = try await store.upsertTrack(TrackDraft(title: "Bertha", filePath: "/Music/a.flac"))
        #expect(try await store.search("bertha").count == 1)

        try await store.deleteTrack(id: id)
        #expect(try await store.search("bertha").isEmpty)
    }

    /// Pengguna yang mengetik `AC/DC` tidak sedang menulis query boolean FTS.
    @Test("karakter sintaks FTS pada masukan pengguna tidak melempar", arguments: [
        "AC/DC", "\"kutip", "OR", "*", "a AND b", "(", "^", "NEAR"
    ])
    func searchToleratesSyntaxCharacters(query: String) async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(title: "Bertha", filePath: "/Music/a.flac"))
        _ = try await store.search(query)   // cukup tidak melempar
    }

    @Test("pencarian kosong mengembalikan daftar kosong, bukan error")
    func emptySearchReturnsNothing() async throws {
        let store = try makeStore()
        #expect(try await store.search("   ").isEmpty)
        #expect(try await store.search("!!!").isEmpty)
    }

    // MARK: - Urutan isi album

    @Test("isi album terurut disc lalu nomor track")
    func albumContentsAreOrdered() async throws {
        let store = try makeStore()
        for (disc, no, title) in [(2, 1, "c"), (1, 2, "b"), (1, 1, "a"), (2, 2, "d")] {
            try await store.upsertTrack(TrackDraft(
                title: title, artistName: "X", albumTitle: "Album",
                trackNo: no, discNo: disc, filePath: "/Music/\(title).flac"
            ))
        }

        let albums = try await store.albums()
        let album = try #require(albums.first)
        let tracks = try await store.tracks(inAlbum: album.id)
        #expect(tracks.map(\.title) == ["a", "b", "c", "d"])
    }

    // MARK: - Status offline di tingkat album

    @Test("v_albums menghitung berapa track yang sudah ada di disk")
    func albumCountsOfflineTracks() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(
            title: "sudah", artistName: "X", albumTitle: "Album", filePath: "/Music/a.flac"
        ))
        try await store.upsertTrack(TrackDraft(
            title: "belum", artistName: "X", albumTitle: "Album",
            source: "archive_org", sourceID: "abc", sourceFile: "b.flac"
        ))

        let album = try #require(try await store.albums().first)
        #expect(album.trackCount == 2)
        #expect(album.offlineCount == 1)
        #expect(album.isPartiallyOffline)
        #expect(!album.isFullyOffline)
    }
}
