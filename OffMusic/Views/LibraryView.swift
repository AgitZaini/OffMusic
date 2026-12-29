import SwiftUI
import LibraryKit

struct LibraryView: View {
    @Environment(LibraryViewModel.self) private var library
    @AppStorage("library.listLayout") private var listLayout = false
    let onDiscover: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                LibraryBanner(onDiscover: onDiscover)
                if library.albums.isEmpty {
                    LibraryEmptyState()
                } else {
                    AlbumToolbar(listLayout: $listLayout)
                    if listLayout {
                        LazyVStack(spacing: 8) {
                            ForEach(library.albums) { AlbumTile(album: $0, isRow: true) }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 152, maximum: 230), spacing: 18)],
                                  spacing: Theme.Spacing.lg) {
                            ForEach(library.albums) { AlbumTile(album: $0) }
                        }
                    }
                }
            }
            .padding(Theme.Spacing.lg)
        }
        .background(Theme.Colors.canvas)
        .sheet(item: Binding(
            get: { library.selectedAlbum },
            set: { if $0 == nil { Task { await library.selectAlbum(nil) } } }
        )) { album in
            AlbumDetailView(album: album)
        }
    }
}

struct LibraryBanner: View {
    @Environment(LibraryViewModel.self) private var library
    @Environment(PlayerViewModel.self) private var player
    let onDiscover: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Perpustakaan")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            Text("\(library.albums.count) album  ·  \(library.counts.total) lagu  ·  \(library.counts.offline) offline")
                .font(Theme.Fonts.body.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
            HStack(spacing: Theme.Spacing.sm) {
                if library.counts.offline > 0 {
                    PillButton(title: "Putar acak", systemImage: "shuffle", onBanner: true) {
                        Task { await player.shuffle(tracks: library.playableTracks()) }
                    }
                } else {
                    PillButton(title: "Tambah folder", systemImage: "folder.badge.plus", onBanner: true) {
                        Task { await library.addFolder() }
                    }
                    .disabled(library.isScanning || library.isImporting)
                }
                PillButton(title: "Temukan", systemImage: "safari", isProminent: false,
                           onBanner: true, action: onDiscover)
            }
            .padding(.top, 13)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, minHeight: 174, alignment: .leading)
        .background {
            RecordBanner()
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .shadow(color: Theme.ink.opacity(0.14), radius: 10, y: 5)
        }
    }
}

struct LibraryEmptyState: View {
    @Environment(LibraryViewModel.self) private var library

    var body: some View {
        EmptyStateView(
            icon: "square.stack",
            title: "Belum ada album",
            message: library.counts.total > 0
                ? "Musik tanpa nama album tetap tersedia di Semua Lagu."
                : "Pilih folder musik atau cari lagu di Temukan. Album akan muncul di sini."
        )
    }
}

struct AlbumToolbar: View {
    @Environment(LibraryViewModel.self) private var library
    @Binding var listLayout: Bool

    var body: some View {
        @Bindable var library = library
        HStack(spacing: 14) {
            Text("Album").font(.system(size: 22, weight: .bold, design: .rounded))
            Spacer()
            Menu {
                Picker("Urutkan album", selection: $library.order) {
                    ForEach(LibraryViewModel.AlbumOrder.allCases, id: \.self) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
            } label: {
                Label(library.order.rawValue, systemImage: "arrow.up.arrow.down")
                    .font(Theme.Fonts.body.weight(.medium))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Urutkan album")

            HStack(spacing: 2) {
                layoutButton(false, "square.grid.2x2.fill", "Tampilan kisi")
                layoutButton(true, "list.bullet", "Tampilan daftar")
            }
            .padding(3)
            .background(Theme.Colors.surface, in: Capsule())
        }
        .foregroundStyle(Theme.Colors.textPrimary)
        .padding(.bottom, -8)
    }

    private func layoutButton(_ isList: Bool, _ icon: String, _ label: String) -> some View {
        Button { listLayout = isList } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 25)
                .foregroundStyle(listLayout == isList ? Theme.Colors.accent : Theme.Colors.textSecondary)
                .background(listLayout == isList ? Theme.Colors.surfaceRaised : .clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(listLayout == isList ? .isSelected : [])
        .help(label)
    }
}

struct AlbumTile: View {
    let album: Album
    var isRow = false
    @Environment(LibraryViewModel.self) private var library
    @Environment(PlayerViewModel.self) private var player
    @State private var isHovering = false

    var body: some View {
        Button {
            Task { await library.selectAlbum(album.id) }
        } label: {
            if isRow {
                HStack(spacing: Theme.Spacing.md) {
                    artwork.frame(width: 56, height: 56)
                    titles
                    Spacer()
                    if !album.isFullyOffline { availability }
                    Text("\(album.trackCount) lagu").font(Theme.Fonts.body)
                    Image(systemName: "chevron.right").font(Theme.Fonts.caption)
                }
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(10)
                .padding(.trailing, 6)
                .cardSurface(radius: Theme.Radius.tile)
            } else {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    artwork.overlay(alignment: .topLeading) {
                        if !album.isFullyOffline {
                            availability.padding(8)
                        }
                    }
                    titles
                }
            }
        }
        .buttonStyle(.plain)
        .overlay(alignment: isRow ? .leading : .bottomTrailing) {
            if album.offlineCount > 0 && isHovering {
                CircleControl(systemImage: "play.fill", size: 36, isFilled: true, help: "Putar album") {
                    Task {
                        let tracks = await library.playableTracks(in: album)
                        if !tracks.isEmpty { await player.play(tracks: tracks, startingAt: 0) }
                    }
                }
                .padding(isRow ? 20 : 10)
                .padding(.bottom, isRow ? 0 : 48)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .help(album.title)
    }

    private var artwork: some View {
        ArtworkView(path: album.artworkPath, albumID: album.id, cornerRadius: isRow ? 10 : 16)
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: Theme.ink.opacity(isHovering ? 0.24 : 0.13), radius: isHovering ? 10 : 5, y: 4)
    }

    private var availability: some View {
        Label(album.offlineCount == 0 ? "Belum diunduh" : "\(album.offlineCount)/\(album.trackCount) offline",
              systemImage: "arrow.down.circle")
            .font(Theme.Fonts.caption)
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.ink.opacity(0.8), in: Capsule())
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(album.title)
                .font(Theme.Fonts.cardTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(album.artistName ?? "Artis tidak diketahui")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
    }
}
