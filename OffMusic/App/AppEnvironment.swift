import Foundation
import LibraryKit
import PlayerKit

/// Wadah dependensi. Dibangun sekali saat aplikasi mulai, lalu diteruskan ke
/// seluruh ViewModel.
///
/// View tidak pernah menyentuh ini langsung — hanya ViewModel yang boleh, sesuai
/// aturan "view tetap tipis" di `CLAUDE.md`.
@MainActor
final class AppEnvironment {

    let database: LibraryDatabase
    let library: LibraryStore
    let folders: FolderStore
    let playlists: PlaylistStore
    let scanner: LibraryScanner
    let player: Player

    /// Kalau database gagal dibuka, aplikasi tetap jalan dengan database di
    /// memori supaya pengguna melihat pesan kesalahan alih-alih layar mati.
    private(set) var startupError: String?

    init() {
        let database: LibraryDatabase
        var startupError: String?
        do {
            database = try LibraryDatabase.open(at: try LibraryDatabase.defaultURL())
        } catch {
            startupError = error.localizedDescription
            database = (try? LibraryDatabase.inMemory()) ?? {
                fatalError("database di memori pun gagal dibuka: \(error)")
            }()
        }

        self.database = database
        self.startupError = startupError
        self.library = LibraryStore(database: database)
        self.folders = FolderStore(database: database)
        self.playlists = PlaylistStore(database: database)

        let artwork = (try? ArtworkCache.defaultDirectory()).map { ArtworkCache(directory: $0) }
        self.scanner = LibraryScanner(
            store: library,
            folders: FolderStore(database: database),
            artwork: artwork
        )
        self.player = Player()
    }

    func start() async {
        await player.start()
    }
}
