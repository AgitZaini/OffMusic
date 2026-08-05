import Foundation
import Testing
import GRDB
@testable import LibraryKit

/// Pengelompokan album memakai `sort_title + artist_id`, dan `artist_id` di sini
/// adalah **album artist**, bukan track artist.
///
/// Dua kesalahan yang saling berlawanan mengintai di sini: mengelompokkan hanya
/// lewat judul membuat semua "Greatest Hits" menyatu, sementara memakai track
/// artist membuat setiap kompilasi "Various Artists" pecah berantakan.
@Suite("Pengelompokan album")
struct AlbumGroupingTests {

    private func makeStore() throws -> LibraryStore {
        LibraryStore(database: try LibraryDatabase.inMemory())
    }

    @Test("dua album berjudul sama dari artis berbeda tidak menyatu")
    func sameTitleDifferentArtistsStaySeparate() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(
            title: "Lagu A", artistName: "Queen", albumTitle: "Greatest Hits",
            filePath: "/Music/queen.flac"
        ))
        try await store.upsertTrack(TrackDraft(
            title: "Lagu B", artistName: "ABBA", albumTitle: "Greatest Hits",
            filePath: "/Music/abba.flac"
        ))

        let albums = try await store.albums()
        #expect(albums.count == 2)
        #expect(Set(albums.compactMap(\.artistName)) == ["Queen", "ABBA"])
    }

    @Test("kompilasi Various Artists tetap satu album meski track artist-nya beda")
    func compilationStaysTogether() async throws {
        let store = try makeStore()
        for (index, artist) in ["Artis Satu", "Artis Dua", "Artis Tiga"].enumerated() {
            try await store.upsertTrack(TrackDraft(
                title: "Lagu \(index)",
                artistName: artist,
                albumTitle: "Kompilasi Musim Panas",
                albumArtistName: "Various Artists",
                trackNo: index + 1,
                filePath: "/Music/\(index).flac",
                isCompilation: true
            ))
        }

        let albums = try await store.albums()
        #expect(albums.count == 1)

        let album = try #require(albums.first)
        #expect(album.trackCount == 3)
        #expect(album.artistName == "Various Artists")

        // Track artist masing-masing tetap tersimpan sendiri-sendiri.
        let tracks = try await store.tracks(inAlbum: album.id)
        #expect(Set(tracks.compactMap(\.artistName)) == ["Artis Satu", "Artis Dua", "Artis Tiga"])
    }

    @Test("tanpa album artist, track artist yang dipakai mengelompokkan")
    func fallsBackToTrackArtist() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(
            title: "A", artistName: "Sigur Rós", albumTitle: "( )", filePath: "/Music/a.flac"
        ))
        try await store.upsertTrack(TrackDraft(
            title: "B", artistName: "Sigur Rós", albumTitle: "( )", filePath: "/Music/b.flac"
        ))

        let albums = try await store.albums()
        #expect(albums.count == 1)
        #expect(albums.first?.trackCount == 2)
    }

    @Test("ejaan artis yang berbeda jatuh ke baris artist yang sama", arguments: [
        ["The Beatles", "Beatles, The", "the beatles"],
        ["Sigur Rós", "Sigur Ros"],
        ["AC/DC", "AC-DC"]
    ])
    func artistSpellingsCollapse(spellings: [String]) async throws {
        let store = try makeStore()
        for (index, name) in spellings.enumerated() {
            try await store.upsertTrack(TrackDraft(
                title: "Lagu \(index)", artistName: name, filePath: "/Music/\(index).flac"
            ))
        }

        let count = try await store.database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT count(*) FROM artists")!
        }
        #expect(count == 1, "\(spellings) menghasilkan \(count) baris artist")
    }

    @Test("album tanpa artist sama sekali tetap punya identitas yang stabil")
    func albumWithoutArtistStillGroups() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(title: "A", albumTitle: "Tanpa Artis", filePath: "/Music/a.flac"))
        try await store.upsertTrack(TrackDraft(title: "B", albumTitle: "Tanpa Artis", filePath: "/Music/b.flac"))

        let albums = try await store.albums()
        #expect(albums.count == 1)
        #expect(albums.first?.trackCount == 2)
        #expect(albums.first?.artistName == nil)
    }

    @Test("tahun album terisi dari track pertama yang punya tahun")
    func albumYearFillsInFromAnyTrack() async throws {
        let store = try makeStore()
        try await store.upsertTrack(TrackDraft(
            title: "A", artistName: "X", albumTitle: "Album", year: nil, filePath: "/Music/a.flac"
        ))
        try await store.upsertTrack(TrackDraft(
            title: "B", artistName: "X", albumTitle: "Album", year: 1977, filePath: "/Music/b.flac"
        ))

        #expect(try await store.albums().first?.year == 1977)
    }
}

@Suite("Normalisasi")
struct NormalizeTests {

    @Test("kunci pengurutan", arguments: [
        ("The Beatles", "beatles"),
        ("Beatles, The", "beatles"),
        ("  The   Beatles  ", "beatles"),
        ("Sigur Rós", "sigur ros"),
        ("AC/DC", "ac dc"),
        ("Godspeed You! Black Emperor", "godspeed you black emperor"),
        ("A Tribe Called Quest", "tribe called quest"),
        ("An Awesome Wave", "awesome wave")
    ])
    func producesStableSortKeys(input: String, expected: String) {
        #expect(Normalize.sortKey(input) == expected)
    }

    /// Tanda baca jadi spasi, bukan dihapus — kalau dihapus, "rock/pop" akan
    /// menyatu menjadi "rockpop" dan bertabrakan dengan judul lain.
    @Test("tanda baca menjadi spasi, tidak dihapus")
    func punctuationBecomesSpace() {
        #expect(Normalize.sortKey("rock/pop") == "rock pop")
        #expect(Normalize.sortKey("rock-pop") == "rock pop")
    }

    @Test("teks kosong memakai cadangan")
    func emptyFallsBack() {
        #expect(Normalize.sortKeyOrFallback("", fallback: "cadangan") == "cadangan")
        #expect(Normalize.sortKeyOrFallback("!!!", fallback: "cadangan") == "cadangan")
        #expect(Normalize.sortKeyOrFallback(nil, fallback: "cadangan") == "cadangan")
    }
}
