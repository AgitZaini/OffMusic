import SwiftUI
import UniformTypeIdentifiers
import LibraryKit

/// Perpustakaan iOS, memakai bahasa visual yang sama dengan macOS (`Theme`) —
/// lavender lembut, aksen ungu, tipografi rounded — ditata ulang untuk
/// `NavigationStack` + `List` bertumpuk, bukan sidebar lebar.
struct LibraryListView: View {

    @Environment(LibraryViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        @Bindable var model = model

        // Album yang belum satu pun lagunya terunduh disembunyikan — membukanya
        // cuma akan menampilkan daftar track kosong sejak TrackRow juga
        // menyaring yang belum diunduh.
        let visibleAlbums = model.albums.filter { $0.offlineCount > 0 }

        NavigationStack {
            Group {
                if model.isSearching {
                    searchResults
                } else if visibleAlbums.isEmpty {
                    EmptyStateView(
                        icon: "folder.badge.plus",
                        title: "Perpustakaan masih kosong",
                        message: "Tambahkan folder musik dari disk, lalu OffMusic akan memindai dan membaca tag-nya.",
                        actionTitle: "Tambah folder musik",
                        action: { model.startAddingFolder() }
                    )
                } else {
                    List {
                        if let status = model.scanStatus {
                            Text(status)
                                .font(Theme.Fonts.caption)
                                .foregroundStyle(Theme.Colors.accent)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }

                        ForEach(visibleAlbums) { album in
                            NavigationLink(value: album.id) {
                                AlbumRow(album: album)
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Perpustakaan")
            .searchable(text: $model.searchText, prompt: "Cari di perpustakaan")
            .navigationDestination(for: Int64.self) { albumID in
                if let album = model.albums.first(where: { $0.id == albumID }) {
                    AlbumTracksView(album: album)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.startAddingFolder()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .tint(Theme.Colors.accent)
                }
            }
            .fileImporter(
                isPresented: $model.isPickingFolder,
                allowedContentTypes: [.folder]
            ) { result in
                Task { await model.handlePickedFolder(result) }
            }
            .alert(
                "Terjadi kesalahan",
                isPresented: Binding(
                    get: { model.errorMessage != nil },
                    set: { if !$0 { model.dismissError() } }
                )
            ) {
                Button("OK") { model.dismissError() }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .task {
            await model.load()
            if !model.folders.isEmpty { await model.scan() }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let visible = model.searchResults.filter(\.isOffline)

        if visible.isEmpty {
            EmptyStateView(
                icon: "magnifyingglass",
                title: "Tidak ada hasil",
                message: "Coba kata kunci lain. Pencarian mencakup judul, artis, dan album."
            )
        } else {
            List {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, track in
                    TrackRow(track: track, isCurrent: playerModel.currentTrack?.id == track.id)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task {
                                await playerModel.play(tracks: visible, selecting: track)
                            }
                        }
                        .contextMenu { AddToPlaylistMenu(track: track) }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

struct AlbumRow: View {
    let album: Album

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ArtworkView(path: album.artworkPath)
                .frame(width: 56, height: 56)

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

            Spacer()

            if album.isPartiallyOffline {
                StatusBadge(text: "\(album.offlineCount)/\(album.trackCount)",
                            systemImage: "arrow.down.circle")
            }
        }
        .padding(Theme.Spacing.sm)
        .cardSurface(radius: Theme.Radius.row)
    }
}

struct AlbumTracksView: View {
    let album: Album

    @Environment(LibraryViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel

    private var visibleTracks: [Track] { model.albumTracks.filter(\.isOffline) }

    var body: some View {
        List {
            Section {
                AlbumTracksHeader(album: album)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                TrackRow(
                    track: track,
                    index: track.trackNo ?? index + 1,
                    isCurrent: playerModel.currentTrack?.id == track.id
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    Task { await playerModel.play(tracks: visibleTracks, selecting: track) }
                }
                .contextMenu { AddToPlaylistMenu(track: track) }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.canvas)
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.selectAlbum(album.id) }
    }
}

private struct AlbumTracksHeader: View {
    let album: Album

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            ArtworkView(path: album.artworkPath, cornerRadius: Theme.Radius.card)
                .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 4) {
                Text(album.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.sectionTitle)
                    .foregroundStyle(Theme.Colors.accent)
                Text(subtitle)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let year = album.year { parts.append(String(year)) }
        parts.append("\(album.trackCount) lagu")
        parts.append(TimeFormat.string(milliseconds: album.totalDurationMS))
        return parts.joined(separator: " · ")
    }
}

struct TrackRow: View {
    let track: Track
    var index: Int?
    var isCurrent: Bool = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Group {
                if isCurrent {
                    Image(systemName: "waveform")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.Colors.accent)
                } else {
                    Text(index.map { String(format: "%02d", $0) } ?? "—")
                        .font(Theme.Fonts.monoTime)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(isCurrent ? Theme.Colors.accent : Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text(track.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            if track.durationMS > 0 {
                Text(TimeFormat.string(milliseconds: track.durationMS))
                    .font(Theme.Fonts.monoTime)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm + 2)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(isCurrent ? Theme.Colors.accentSoft : .clear)
        )
    }
}

/// Sampul album dimuat dari path berkas di disk lewat `UIImage`, padanan iOS
/// untuk `NSImage` yang dipakai versi macOS.
struct ArtworkView: View {
    let path: String?
    var cornerRadius: CGFloat = Theme.Radius.tile

    var body: some View {
        Group {
            if let path, let image = ArtworkLoader.shared.image(at: path) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Theme.Colors.artworkPlaceholder
                    Image(systemName: "music.note")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Theme.Colors.textSecondary.opacity(0.7))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Cache gambar di memori, padanan `ArtworkLoader` macOS — tanpa ini
/// `Image(contentsOfFile:)` membaca ulang dari disk setiap kali List
/// menggambar ulang baris saat digulir.
final class ArtworkLoader: @unchecked Sendable {
    static let shared = ArtworkLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let lock = NSLock()

    private init() {
        cache.countLimit = 400
    }

    func image(at path: String?) -> UIImage? {
        guard let path else { return nil }
        let key = path as NSString

        if let cached = lock.withLock({ cache.object(forKey: key) }) { return cached }
        guard let image = UIImage(contentsOfFile: path) else { return nil }
        lock.withLock { cache.setObject(image, forKey: key) }
        return image
    }
}
