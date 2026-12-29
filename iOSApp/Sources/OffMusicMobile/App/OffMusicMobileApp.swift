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

    /// Jembatan ke Layar Terkunci & Pusat Kendali. Bukan ViewModel — tidak ada
    /// layar yang memakainya — tapi umurnya sepanjang aplikasi, jadi dipegang
    /// di sini bersama yang lain.
    @State private var nowPlaying: NowPlayingCenter

    init() {
        let environment = AppEnvironment()
        let playerModel = PlayerViewModel(player: environment.player)
        _environment = State(initialValue: environment)
        _libraryModel = State(initialValue: LibraryViewModel(environment: environment))
        _playerModel = State(initialValue: playerModel)
        _discoverModel = State(initialValue: DiscoverViewModel(environment: environment))
        _downloadsModel = State(initialValue: DownloadsViewModel(environment: environment))
        _playlistModel = State(initialValue: PlaylistViewModel(environment: environment))
        _nowPlaying = State(initialValue: NowPlayingCenter(player: playerModel))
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
                    nowPlaying.start()
                    downloadsModel.start()
                    await playlistModel.load()
                }
        }
    }
}
