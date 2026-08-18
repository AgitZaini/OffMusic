import Foundation
import Observation
import LibraryKit

/// Daftar playlist dan isinya.
@MainActor
@Observable
public final class PlaylistViewModel {

    private let environment: AppEnvironment

    private(set) var playlists: [PlaylistStore.Playlist] = []
    private(set) var tracks: [Track] = []
    private(set) var errorMessage: String?

    var selectedID: Int64?
    var isCreating = false
    var newName = ""

    var selected: PlaylistStore.Playlist? {
        playlists.first { $0.id == selectedID }
    }

    public init(environment: AppEnvironment) {
        self.environment = environment
    }

    public func load() async {
        do {
            playlists = try await environment.playlists.all()
            if selectedID == nil { selectedID = playlists.first?.id }
            await loadTracks()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func select(_ id: Int64?) async {
        selectedID = id
        await loadTracks()
    }

    private func loadTracks() async {
        guard let selectedID else {
            tracks = []
            return
        }
        do {
            tracks = try await environment.playlists.tracks(inPlaylist: selectedID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Mengubah

    func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            let id = try await environment.playlists.create(name: name)
            newName = ""
            isCreating = false
            await load()
            await select(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ playlist: PlaylistStore.Playlist) async {
        do {
            try await environment.playlists.delete(playlistID: playlist.id)
            if selectedID == playlist.id { selectedID = nil }
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func add(_ track: Track, to playlistID: Int64) async {
        do {
            try await environment.playlists.append(trackID: track.id, toPlaylist: playlistID)
            if playlistID == selectedID { await loadTracks() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ track: Track) async {
        guard let selectedID else { return }
        do {
            try await environment.playlists.remove(trackID: track.id, fromPlaylist: selectedID)
            await loadTracks()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Memindahkan track ke posisi baru.
    ///
    /// Hanya satu baris yang ditulis, berkat posisi bertipe REAL — menggeser
    /// satu lagu di playlist berisi seribu lagu tidak menyentuh 999 baris lain.
    func move(from source: IndexSet, to destination: Int) async {
        guard let selectedID, let index = source.first, index < tracks.count else { return }
        let track = tracks[index]

        // `onMove` memberi indeks tujuan dalam koordinat daftar *sebelum*
        // pemindahan, jadi geser satu saat menurunkan posisi.
        let target = destination > index ? destination - 1 : destination

        do {
            try await environment.playlists.move(
                trackID: track.id, inPlaylist: selectedID, toIndex: target
            )
            await loadTracks()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() { errorMessage = nil }
}
