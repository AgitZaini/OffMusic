import SwiftUI
import AppKit
import LibraryKit
import PlayerKit

@main
struct OffMusicApp: App {

    /// Mode potret tampilan: merender layar ke PNG lalu keluar, tanpa membuka
    /// jendela. Dijalankan dari `AppDelegate` supaya AppKit sudah siap.
    static var snapshotDirectory: String? {
        guard let index = CommandLine.arguments.firstIndex(of: "--snapshot"),
              CommandLine.arguments.count > index + 1 else { return nil }
        return CommandLine.arguments[index + 1]
    }

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var environment: AppEnvironment
    @State private var libraryModel: LibraryViewModel
    @State private var playerModel: PlayerViewModel
    @State private var discoverModel: DiscoverViewModel
    @State private var downloadsModel: DownloadsViewModel
    @State private var playlistModel: PlaylistViewModel

    init() {
        let environment = AppEnvironment(inMemory: Self.snapshotDirectory != nil)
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
                .frame(minWidth: 900, minHeight: 620)
                .task {
                    guard Self.snapshotDirectory == nil else { return }
                    await environment.start()
                    playerModel.start()
                    downloadsModel.start()
                    // Daftarkan folder unduhan sebelum memulai pemantauan.
                    await libraryModel.load()
                    await playlistModel.load()
                    if !libraryModel.folders.isEmpty { await libraryModel.scan() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Pemutaran") {
                Button("Putar / Jeda") {
                    Task { await playerModel.playPause() }
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Berikutnya") {
                    Task { await playerModel.next() }
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)

                Button("Sebelumnya") {
                    Task { await playerModel.previous() }
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Divider()

                Button("Acak") {
                    Task { await playerModel.toggleShuffle() }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Ulangi") {
                    Task { await playerModel.cycleRepeatMode() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }

            CommandMenu("Perpustakaan") {
                Button("Tambah Folder Musik…") {
                    Task { await libraryModel.addFolder() }
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Pindai Ulang") {
                    Task { await libraryModel.scan() }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}

/// Aplikasi ini dibangun lewat SwiftPM, bukan target aplikasi Xcode, jadi
/// kebijakan aktivasinya perlu ditetapkan sendiri — tanpa ini jendelanya muncul
/// tanpa menu bar dan tidak bisa dijadikan aplikasi terdepan.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let directory = OffMusicApp.snapshotDirectory {
            Task { @MainActor in
                await Snapshot.run(outputDirectory: directory)
                NSApplication.shared.terminate(nil)
            }
            return
        }

        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
