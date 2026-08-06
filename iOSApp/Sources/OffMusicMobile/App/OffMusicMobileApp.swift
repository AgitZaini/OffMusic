import SwiftUI
import LibraryKit
import PlayerKit

@main
struct OffMusicMobileApp: App {

    @State private var environment = AppEnvironment()
    @State private var libraryModel: LibraryViewModel
    @State private var playerModel: PlayerViewModel

    init() {
        let environment = AppEnvironment()
        _environment = State(initialValue: environment)
        _libraryModel = State(initialValue: LibraryViewModel(environment: environment))
        _playerModel = State(initialValue: PlayerViewModel(player: environment.player))
    }

    var body: some Scene {
        WindowGroup {
            LibraryListView()
                .environment(libraryModel)
                .environment(playerModel)
                .task {
                    await environment.start()
                    playerModel.start()
                }
        }
    }
}
