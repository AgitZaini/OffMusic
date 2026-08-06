import SwiftUI
import LibraryKit

/// Kerangka jendela: sidebar, isi, dan mini player yang selalu menempel di bawah.
struct RootView: View {

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel

    @State private var section: Section = .albums
    @State private var showsNowPlaying = false

    enum Section: String, CaseIterable, Identifiable {
        case albums, songs, playlists, queue, discover, downloads

        var id: String { rawValue }

        var title: String {
            switch self {
            case .albums: "Album"
            case .songs: "Semua Lagu"
            case .playlists: "Playlist"
            case .queue: "Antrian"
            case .discover: "Temukan"
            case .downloads: "Unduhan"
            }
        }

        var icon: String {
            switch self {
            case .albums: "square.grid.2x2.fill"
            case .songs: "music.note.list"
            case .playlists: "music.note.list"
            case .queue: "list.bullet.indent"
            case .discover: "globe"
            case .downloads: "arrow.down.circle"
            }
        }

        /// Menemukan dan mengunduh dipisahkan dari perpustakaan lokal di
        /// sidebar. Ini soal alur kerja, bukan soal asal berkas: setelah
        /// terunduh, lagunya masuk ke Album dan Semua Lagu seperti musik lokal
        /// mana pun — tidak ada tab "Online" yang menampung mereka terpisah.
        var isLibrarySection: Bool {
            switch self {
            case .albums, .songs, .playlists, .queue: true
            case .discover, .downloads: false
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            HStack(spacing: 0) {
                content
                if showsNowPlaying {
                    Divider().overlay(Theme.Colors.separator)
                    NowPlayingPanel(onClose: { showsNowPlaying = false })
                        .frame(width: 320)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerBar(isNowPlayingOpen: $showsNowPlaying)
        }
        .background(Theme.Colors.canvas)
        .animation(.easeInOut(duration: 0.22), value: showsNowPlaying)
        .task {
            await libraryModel.load()
            // Pemindaian saat dibuka bersifat inkremental — berkas yang mtime-nya
            // tidak berubah tidak dibuka sama sekali, jadi ini murah bahkan untuk
            // perpustakaan besar. Gunanya menangkap berkas yang ditambahkan atau
            // dihapus selagi aplikasi tertutup.
            if !libraryModel.folders.isEmpty {
                await libraryModel.scan()
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        @Bindable var libraryModel = libraryModel

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("OffMusic")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.top, Theme.Spacing.sm)

            searchField

            VStack(spacing: 2) {
                ForEach(Section.allCases.filter(\.isLibrarySection)) { item in
                    sidebarRow(item)
                }

                Divider()
                    .overlay(Theme.Colors.separator)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)

                ForEach(Section.allCases.filter { !$0.isLibrarySection }) { item in
                    sidebarRow(item)
                }
            }

            Spacer()

            libraryFooter
        }
        .padding(.vertical, Theme.Spacing.md)
        .frame(minWidth: 216)
        .background(Theme.Colors.canvas)
    }

    private var searchField: some View {
        @Bindable var libraryModel = libraryModel

        return HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Colors.textSecondary)

            TextField("Cari di perpustakaan", text: $libraryModel.searchText)
                .textFieldStyle(.plain)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)

            if libraryModel.isSearching {
                Button {
                    libraryModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm + 2)
        .padding(.vertical, Theme.Spacing.sm)
        .background(Theme.Colors.surfaceRaised, in: Capsule())
        .padding(.horizontal, Theme.Spacing.md)
    }

    private func sidebarRow(_ item: Section) -> some View {
        Button {
            section = item
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: item.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 20)
                Text(item.title).font(Theme.Fonts.cardTitle)
                Spacer()
            }
            .padding(.horizontal, Theme.Spacing.sm + 2)
            .padding(.vertical, Theme.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(section == item ? Theme.Colors.accentSoft : .clear)
            )
            .foregroundStyle(section == item ? Theme.Colors.accent : Theme.Colors.textSecondary)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Spacing.sm)
    }

    private var libraryFooter: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Divider().overlay(Theme.Colors.separator)

            if libraryModel.isScanning {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Memindai…")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            } else {
                Button {
                    Task { await libraryModel.scan() }
                } label: {
                    Label("Pindai ulang", systemImage: "arrow.clockwise")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Button {
                Task { await libraryModel.addFolder() }
            } label: {
                Label("Tambah folder musik", systemImage: "folder.badge.plus")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Spacing.md)
    }

    // MARK: - Isi

    @ViewBuilder
    private var content: some View {
        if libraryModel.isSearching {
            SearchResultsView()
        } else {
            switch section {
            case .albums:    LibraryView()
            case .songs:     AllSongsView()
            case .playlists: PlaylistView()
            case .queue:     QueueView()
            case .discover:  DiscoverView()
            case .downloads: DownloadsView()
            }
        }
    }
}
