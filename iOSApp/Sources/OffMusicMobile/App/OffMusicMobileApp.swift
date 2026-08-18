import SwiftUI
import OffMusicMobileUI

@main
struct OffMusicMobileApp: App {

    @State private var environment = AppEnvironment()
    @State private var libraryModel: LibraryViewModel
    @State private var playerModel: PlayerViewModel
    @State private var discoverModel: DiscoverViewModel
    @State private var downloadsModel: DownloadsViewModel
    @State private var playlistModel: PlaylistViewModel

    init() {
        let environment = AppEnvironment()
        _environment = State(initialValue: environment)
        _libraryModel = State(initialValue: LibraryViewModel(environment: environment))
        _playerModel = State(initialValue: PlayerViewModel(player: environment.player))
        _discoverModel = State(initialValue: DiscoverViewModel(environment: environment))
        _downloadsModel = State(initialValue: DownloadsViewModel(environment: environment))
        _playlistModel = State(initialValue: PlaylistViewModel(environment: environment))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(libraryModel)
                .environment(playerModel)
                .environment(discoverModel)
                .environment(downloadsModel)
                .environment(playlistModel)
                .task {
                    await environment.start()
                    playerModel.start()
                    downloadsModel.start()
                    await playlistModel.load()
                }
        }
    }
}
