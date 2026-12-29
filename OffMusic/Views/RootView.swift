import SwiftUI
import LibraryKit

/// Kerangka jendela: sidebar, isi, dan mini player yang selalu menempel di bawah.
struct RootView: View {

    @Environment(LibraryViewModel.self) private var libraryModel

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
            case .songs: "music.note"
            case .playlists: "music.note.list"
            case .queue: "list.bullet.indent"
            case .discover: "safari"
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
            LibrarySidebar(section: $section)
                .navigationSplitViewColumnWidth(min: 206, ideal: 218, max: 264)
        } detail: {
            GeometryReader { geometry in
                let compact = geometry.size.width < 895
                HStack(spacing: 0) {
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showsNowPlaying && !compact { panel }
                }
                .overlay(alignment: .trailing) {
                    if showsNowPlaying && compact {
                        Theme.ink.opacity(0.24).onTapGesture { showsNowPlaying = false }
                        panel.shadow(color: .black.opacity(0.18), radius: 16)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayerBar(isNowPlayingOpen: $showsNowPlaying)
        }
        .background(Theme.Colors.canvas)
        .tint(Theme.Colors.accent)
        .animation(.easeInOut(duration: 0.22), value: showsNowPlaying)
        .onChange(of: section) { showsNowPlaying = false }
        .alert("Perpustakaan", isPresented: Binding(
            get: { libraryModel.errorMessage != nil },
            set: { if !$0 { libraryModel.dismissError() } }
        )) {
            Button("Tutup") { libraryModel.dismissError() }
        } message: {
            Text(libraryModel.errorMessage ?? "")
        }
    }

    private var panel: some View {
        ScrollView { NowPlayingPanel(onClose: { showsNowPlaying = false }) }
            .background(Theme.Colors.surface)
            .frame(width: 320)
            .transition(.move(edge: .trailing))
    }

    // MARK: - Isi

    @ViewBuilder
    private var content: some View {
        if libraryModel.isSearching {
            SearchResultsView()
        } else {
            switch section {
            case .albums:    LibraryView { section = .discover }
            case .songs:     AllSongsView()
            case .playlists: PlaylistView()
            case .queue:     QueueView()
            case .discover:  DiscoverView()
            case .downloads: DownloadsView()
            }
        }
    }
}

struct LibrarySidebar: View {
    @Environment(LibraryViewModel.self) private var library
    @Binding var section: RootView.Section
    @FocusState private var searching: Bool
    @State private var hovered: RootView.Section?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 9) {
                Image(systemName: "waveform")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Theme.violet.gradient, in: RoundedRectangle(cornerRadius: 10))
                Text("OffMusic")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
            .padding(.leading, 6)

            searchField
            group("Koleksi", librarySection: true)
            group("Jelajahi", librarySection: false)
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 20)
        .background(Theme.Colors.surface)
    }

    private var searchField: some View {
        @Bindable var library = library
        return HStack(spacing: 8) {
            Button { searching = true } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f")
            .accessibilityLabel("Cari musik")
            TextField("Cari musik", text: $library.searchText)
                .textFieldStyle(.plain)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textPrimary)
                .focused($searching)
                .onExitCommand { library.searchText = ""; searching = false }
            if !library.searchText.isEmpty {
                Button { library.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hapus pencarian")
            } else {
                Text("⌘F").font(Theme.Fonts.caption)
            }
        }
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, 11)
        .frame(height: 35)
        .background(Theme.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(searching ? Theme.Colors.accent : Theme.Colors.separator)
        }
    }

    private func group(_ title: String, librarySection: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(Theme.Fonts.eyebrow).tracking(1.2)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.leading, 12)
                .padding(.bottom, 4)
            ForEach(RootView.Section.allCases.filter { $0.isLibrarySection == librarySection }) { item in
                let selected = section == item && !library.isSearching
                Button {
                    library.searchText = ""
                    searching = false
                    section = item
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon)
                            .font(.system(size: 14, weight: .semibold)).frame(width: 20)
                        Text(item.title).font(Theme.Fonts.body.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(
                        selected ? Theme.violet : (hovered == item ? Theme.Colors.surfaceRaised : .clear),
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                    .foregroundStyle(selected ? .white : Theme.Colors.textPrimary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { hovered = $0 ? item : nil }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                Task { await library.addFolder() }
            } label: {
                Label("Tambah folder", systemImage: "folder.badge.plus")
                    .font(Theme.Fonts.body.weight(.semibold))
            }
            .buttonStyle(.plain)
            .disabled(library.isScanning || library.isImporting)
            Spacer()
            if library.isScanning || library.isImporting {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    Task { await library.scan() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Theme.Colors.surfaceRaised, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Pindai ulang (⌘R)")
                .accessibilityLabel("Pindai ulang")
            }
        }
        .foregroundStyle(Theme.Colors.accent)
        .padding(.horizontal, 6)
        .padding(.top, 12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Colors.separator).frame(height: 1) }
        .help(library.scanStatus ?? "Kelola folder musik")
    }
}
