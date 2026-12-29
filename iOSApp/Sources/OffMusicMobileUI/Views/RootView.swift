import SwiftUI

/// Kerangka aplikasi iOS: bar tab, satu per section yang ada di sidebar
/// `RootView` macOS, dengan mini player menempel di atas bar tab — padanan
/// mobile untuk sidebar lebar yang cuma masuk akal di layar besar.
public struct RootView: View {

    @Environment(PlayerViewModel.self) private var playerModel

    /// Sengaja dipegang di sini, bukan di dalam `MiniPlayerBar` sendiri —
    /// `MiniPlayerBar` hidup di dalam `tabViewBottomAccessory`, wadah dengan
    /// siklus hidup/status ekspansi sendiri yang tidak sepenuhnya kita
    /// kendalikan. `@State` yang disimpan di dalam kontennya bisa ikut ter-reset
    /// oleh wadah itu, membuat sheet yang sedang terbuka tertutup sendiri
    /// tanpa diminta. Menyimpannya di `RootView` yang stabil menghindari itu.
    @State private var showsNowPlaying = false

    public init() {}

    public var body: some View {
        tabs
            .tint(Theme.Colors.accent)
            .modifier(MiniPlayerAccessory(
                isVisible: playerModel.currentTrack != nil,
                showsNowPlaying: $showsNowPlaying
            ))
            .sheet(isPresented: $showsNowPlaying) {
                NowPlayingView()
            }
            // Di sini, bukan di `MiniPlayerBar`: kalau semua track gagal diputar
            // tidak ada track aktif, jadi bilah itu sendiri tidak tampil.
            .alert(
                "Lagu tidak bisa diputar",
                isPresented: Binding(
                    get: { playerModel.notice != nil },
                    set: { if !$0 { playerModel.dismissNotice() } }
                )
            ) {
                Button("OK") { playerModel.dismissNotice() }
            } message: {
                Text(playerModel.notice ?? "")
            }
    }

    private var tabs: some View {
        TabView {
            LibraryListView()
                .tabItem { Label("Perpustakaan", systemImage: "square.grid.2x2.fill") }

            AllSongsView()
                .tabItem { Label("Semua Lagu", systemImage: "music.note.list") }

            PlaylistView()
                .tabItem { Label("Playlist", systemImage: "music.note.list") }

            QueueView()
                .tabItem { Label("Antrian", systemImage: "list.bullet.indent") }

            DiscoverView()
                .tabItem { Label("Temukan", systemImage: "globe") }

            DownloadsView()
                .tabItem { Label("Unduhan", systemImage: "arrow.down.circle") }
        }
    }
}

/// Menempatkan `MiniPlayerBar` di atas bar tab.
///
/// iOS 26 mengganti bar tab jadi bentuk pil melayang ("Liquid Glass") — trik
/// lama `.safeAreaInset(edge: .bottom)` di atas `TabView` tidak tahu cara
/// menyisakan ruang untuknya lagi, jadi mini player menimpa bar tab alih-alih
/// menumpuk di atasnya. `tabViewBottomAccessory` adalah API resmi Apple untuk
/// pola ini (dipakai app Music/Podcasts bawaan), tapi baru ada di iOS 26 —
/// perangkat di bawah itu tetap pakai cara lama karena bar tabnya masih
/// bentuk lama yang tidak bermasalah dengan `safeAreaInset`.
private struct MiniPlayerAccessory: ViewModifier {
    let isVisible: Bool
    @Binding var showsNowPlaying: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // `tabViewBottomAccessory` selalu menggambar wadah pilnya begitu
            // modifier ini dipasang, walau isinya kosong — makanya modifier-nya
            // sendiri yang harus bersyarat, bukan cuma isinya, kalau tidak pil
            // kosong tetap tampil saat tidak ada yang diputar.
            if isVisible {
                content.tabViewBottomAccessory {
                    MiniPlayerBar(showsNowPlaying: $showsNowPlaying)
                }
            } else {
                content
            }
        } else {
            content.safeAreaInset(edge: .bottom) {
                if isVisible { MiniPlayerBar(showsNowPlaying: $showsNowPlaying) }
            }
        }
    }
}

// MARK: - Xcode Preview
//
// Wiring-nya sama persis dengan `OffMusicMobileApp.swift`, minus
// `environment.start()` — canvas cuma butuh tata letak & data yang sudah ada,
// bukan sesi audio yang benar-benar berjalan. Memakai `AppEnvironment()` asli
// berarti data yang tampil di canvas adalah perpustakaan sungguhan di
// simulator/Mac ini, bukan data palsu — ketik ulang kode dan canvas
// menggambar ulang dalam hitungan detik, tanpa build-install-launch penuh.
#Preview {
    let environment = AppEnvironment()
    RootView()
        .environment(LibraryViewModel(environment: environment))
        .environment(PlayerViewModel(player: environment.player))
        .environment(DiscoverViewModel(environment: environment))
        .environment(DownloadsViewModel(environment: environment))
        .environment(PlaylistViewModel(environment: environment))
}
