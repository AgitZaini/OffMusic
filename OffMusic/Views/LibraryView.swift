import SwiftUI
import LibraryKit

/// Grid album. `LazyVGrid` di dalam `ScrollView` — perpustakaan 50.000 track
/// harus tetap mulus, jadi sel hanya dibuat saat benar-benar terlihat.
struct LibraryView: View {

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel

    private let columns = [
        GridItem(.adaptive(minimum: 168, maximum: 220), spacing: Theme.Spacing.md)
    ]

    var body: some View {
        Group {
            if libraryModel.albums.isEmpty {
                EmptyStateView(
                    icon: "folder.badge.plus",
                    title: "Perpustakaan masih kosong",
                    message: "Tambahkan folder musik dari disk, lalu OffMusic akan memindai dan membaca tag-nya.",
                    actionTitle: "Tambah folder musik",
                    action: { Task { await libraryModel.addFolder() } }
                )
            } else {
                grid
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Album")
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header

                LazyVGrid(columns: columns, spacing: Theme.Spacing.lg) {
                    ForEach(libraryModel.albums) { album in
                        AlbumTile(album: album)
                            .onTapGesture {
                                Task { await libraryModel.selectAlbum(album.id) }
                            }
                    }
                }
            }
            .padding(Theme.Spacing.lg)
        }
        .sheet(item: Binding(
            get: { libraryModel.selectedAlbum },
            set: { _ in Task { await libraryModel.selectAlbum(nil) } }
        )) { album in
            AlbumDetailView(album: album)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Perpustakaan")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            Text("\(libraryModel.albums.count) album · \(totalTracks) lagu")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)

            if let status = libraryModel.scanStatus {
                Text(status)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.accent)
                    .padding(.top, 2)
            }
        }
    }

    private var totalTracks: Int {
        libraryModel.albums.reduce(0) { $0 + $1.trackCount }
    }
}

/// Satu kotak album di grid.
struct AlbumTile: View {
    let album: Album

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(path: album.artworkPath)
                    .aspectRatio(1, contentMode: .fit)

                if isHovering {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.white, Theme.Colors.accent)
                        .padding(Theme.Spacing.sm)
                        .transition(.opacity.combined(with: .scale))
                }

                // Album yang unduhannya belum tuntas ditandai — bedanya penting,
                // karena track tanpa berkas tidak bisa diputar.
                if album.isPartiallyOffline {
                    StatusBadge(text: "\(album.offlineCount)/\(album.trackCount)",
                                systemImage: "arrow.down.circle")
                        .padding(Theme.Spacing.xs)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(album.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)

                Text(album.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(Theme.Spacing.sm)
        .cardSurface()
        .scaleEffect(isHovering ? 1.02 : 1)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }
}
