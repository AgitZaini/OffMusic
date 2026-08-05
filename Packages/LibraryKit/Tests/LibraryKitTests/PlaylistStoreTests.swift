import Foundation
import Testing
import GRDB
@testable import LibraryKit

/// `playlist_tracks.position` bertipe REAL supaya drag-and-drop tidak perlu
/// menulis ulang seluruh baris playlist.
@Suite("Playlist")
struct PlaylistStoreTests {

    private func makeFixture(trackCount: Int = 5) async throws
        -> (LibraryStore, PlaylistStore, Int64, [Int64]) {
        let database = try LibraryDatabase.inMemory()
        let library = LibraryStore(database: database)
        let playlists = PlaylistStore(database: database)

        var trackIDs: [Int64] = []
        for index in 0..<trackCount {
            trackIDs.append(try await library.upsertTrack(TrackDraft(
                title: "Lagu \(index)", filePath: "/Music/\(index).flac"
            )))
        }
        let playlistID = try await playlists.create(name: "Uji")
        return (library, playlists, playlistID, trackIDs)
    }

    private func positions(_ store: PlaylistStore, _ playlistID: Int64) async throws -> [Double] {
        try await store.database.writer.read { db in
            try Double.fetchAll(db, sql: """
                SELECT position FROM playlist_tracks WHERE playlist_id = ? ORDER BY position
                """, arguments: [playlistID])
        }
    }

    @Test("menambah di akhir menjaga urutan")
    func appendKeepsOrder() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 3)
        for id in trackIDs {
            try await playlists.append(trackID: id, toPlaylist: playlistID)
        }

        let tracks = try await playlists.tracks(inPlaylist: playlistID)
        #expect(tracks.map(\.title) == ["Lagu 0", "Lagu 1", "Lagu 2"])
    }

    /// Inti dari memakai REAL: menyisip di tengah hanya menulis satu baris.
    @Test("menyisip di tengah tidak menyentuh baris lain")
    func insertingInMiddleTouchesOneRow() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 3)
        try await playlists.append(trackID: trackIDs[0], toPlaylist: playlistID)
        try await playlists.append(trackID: trackIDs[1], toPlaylist: playlistID)

        let before = try await positions(playlists, playlistID)
        try await playlists.insert(trackID: trackIDs[2], toPlaylist: playlistID, atIndex: 1)
        let after = try await positions(playlists, playlistID)

        // Posisi lama masih ada persis seperti semula; yang baru menyelip di antara.
        #expect(after.count == 3)
        #expect(after.contains(before[0]))
        #expect(after.contains(before[1]))
        #expect(after[1] == (before[0] + before[1]) / 2)

        let tracks = try await playlists.tracks(inPlaylist: playlistID)
        #expect(tracks.map(\.title) == ["Lagu 0", "Lagu 2", "Lagu 1"])
    }

    @Test("menyisip di posisi paling awal")
    func insertsAtHead() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 2)
        try await playlists.append(trackID: trackIDs[0], toPlaylist: playlistID)
        try await playlists.insert(trackID: trackIDs[1], toPlaylist: playlistID, atIndex: 0)

        let tracks = try await playlists.tracks(inPlaylist: playlistID)
        #expect(tracks.map(\.title) == ["Lagu 1", "Lagu 0"])
    }

    /// Pembagian titik-tengah berulang akhirnya kehabisan presisi. Renumber
    /// dijalankan hanya di titik itu — dan urutannya wajib tetap utuh.
    @Test("renumber jalan saat celah terlalu rapat, urutan tetap utuh")
    func renumbersOnlyWhenGapCollapses() async throws {
        let database = try LibraryDatabase.inMemory()
        let library = LibraryStore(database: database)
        let playlists = PlaylistStore(database: database)
        let playlistID = try await playlists.create(name: "Rapat")

        var ids: [Int64] = []
        for index in 0..<40 {
            ids.append(try await library.upsertTrack(TrackDraft(
                title: "Lagu \(index)", filePath: "/Music/\(index).flac"
            )))
        }

        try await playlists.append(trackID: ids[0], toPlaylist: playlistID)
        try await playlists.append(trackID: ids[1], toPlaylist: playlistID)

        // Selalu menyisip di celah yang sama — cara tercepat mengecilkan jarak.
        for index in 2..<40 {
            try await playlists.insert(trackID: ids[index], toPlaylist: playlistID, atIndex: 1)
        }

        let final = try await positions(playlists, playlistID)
        #expect(final.count == 40)

        #expect(final == final.sorted())
        #expect(Set(final).count == final.count, "ada posisi yang bertabrakan")

        // Inti uji ini. Menyisip 38 kali di celah yang sama memecah jarak jadi
        // 1/2^38 ≈ 3.6e-12 — masih terwakili Double, jadi memeriksa tabrakan
        // saja tidak membuktikan apa pun. Yang membuktikan renumber benar-benar
        // jalan adalah jaraknya kembali lega.
        let gaps = zip(final, final.dropFirst()).map { $1 - $0 }
        let smallest = try #require(gaps.min())
        #expect(
            smallest >= PlaylistStore.minimumGap,
            "celah terkecil \(smallest) di bawah ambang — renumber tidak pernah jalan"
        )

        // Track yang terakhir disisipkan tetap berada di indeks 1.
        let tracks = try await playlists.tracks(inPlaylist: playlistID)
        #expect(tracks.count == 40)
        #expect(tracks[0].title == "Lagu 0")
        #expect(tracks[1].title == "Lagu 39")
    }

    @Test("renumber menghasilkan 1, 2, 3, … tanpa mengubah urutan")
    func renumberProducesCleanIntegers() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 4)
        for id in trackIDs {
            try await playlists.append(trackID: id, toPlaylist: playlistID)
        }
        let before = try await playlists.tracks(inPlaylist: playlistID).map(\.title)

        try await playlists.renumber(playlistID: playlistID)

        #expect(try await positions(playlists, playlistID) == [1, 2, 3, 4])
        #expect(try await playlists.tracks(inPlaylist: playlistID).map(\.title) == before)
    }

    @Test("memindahkan track ke indeks lain")
    func movesTrack() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 4)
        for id in trackIDs {
            try await playlists.append(trackID: id, toPlaylist: playlistID)
        }

        // "Lagu 3" dari akhir ke paling awal.
        try await playlists.move(trackID: trackIDs[3], inPlaylist: playlistID, toIndex: 0)
        #expect(try await playlists.tracks(inPlaylist: playlistID).map(\.title)
                == ["Lagu 3", "Lagu 0", "Lagu 1", "Lagu 2"])

        // Lalu ke tengah.
        try await playlists.move(trackID: trackIDs[3], inPlaylist: playlistID, toIndex: 2)
        #expect(try await playlists.tracks(inPlaylist: playlistID).map(\.title)
                == ["Lagu 0", "Lagu 1", "Lagu 3", "Lagu 2"])
    }

    @Test("menghapus track dari playlist tidak menghapus track-nya sendiri")
    func removingFromPlaylistKeepsTrack() async throws {
        let (library, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 2)
        try await playlists.append(trackID: trackIDs[0], toPlaylist: playlistID)
        try await playlists.remove(trackID: trackIDs[0], fromPlaylist: playlistID)

        #expect(try await playlists.tracks(inPlaylist: playlistID).isEmpty)
        #expect(try await library.track(id: trackIDs[0]) != nil)
    }

    @Test("menghapus track dari perpustakaan mengeluarkannya dari playlist")
    func deletingTrackCascadesToPlaylist() async throws {
        let (library, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 2)
        try await playlists.append(trackID: trackIDs[0], toPlaylist: playlistID)
        try await playlists.append(trackID: trackIDs[1], toPlaylist: playlistID)

        try await library.deleteTrack(id: trackIDs[0])

        #expect(try await playlists.tracks(inPlaylist: playlistID).map(\.title) == ["Lagu 1"])
    }

    @Test("menghapus playlist tidak menghapus track-nya")
    func deletingPlaylistKeepsTracks() async throws {
        let (library, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 2)
        for id in trackIDs {
            try await playlists.append(trackID: id, toPlaylist: playlistID)
        }

        try await playlists.delete(playlistID: playlistID)
        #expect(try await library.allTracks().count == 2)
    }

    @Test("menambahkan track yang sudah ada memindahkannya, bukan menduplikasi")
    func addingExistingTrackMovesIt() async throws {
        let (_, playlists, playlistID, trackIDs) = try await makeFixture(trackCount: 3)
        for id in trackIDs {
            try await playlists.append(trackID: id, toPlaylist: playlistID)
        }

        try await playlists.insert(trackID: trackIDs[2], toPlaylist: playlistID, atIndex: 0)

        let tracks = try await playlists.tracks(inPlaylist: playlistID)
        #expect(tracks.count == 3, "track terduplikasi di playlist")
        #expect(tracks.first?.title == "Lagu 2")
    }
}
