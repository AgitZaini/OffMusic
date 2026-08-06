import SwiftUI
import UniformTypeIdentifiers
import LibraryKit

/// Sengaja memakai warna semantik iOS bawaan (`.systemBackground`,
/// `Color.accentColor`, dst.) alih-alih memindahkan `Theme.swift` dari
/// aplikasi macOS.
///
/// ponytail: mendapatkan adaptasi terang/gelap otomatis dari platform lebih
/// sederhana daripada menduplikasi seluruh sistem warna kustom untuk langkah
/// pertama ini. Upgrade ke palet lavender yang sama dengan macOS kalau iOS
/// jadi target yang dipoles, bukan sekadar dibuktikan bisa jalan.
struct LibraryListView: View {

    @Environment(LibraryViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            Group {
                if model.albums.isEmpty {
                    ContentUnavailableView(
                        "Perpustakaan masih kosong",
                        systemImage: "folder.badge.plus",
                        description: Text("Ketuk + untuk menambahkan folder musik.")
                    )
                } else {
                    List(model.albums) { album in
                        NavigationLink(value: album.id) {
                            AlbumRow(album: album)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Perpustakaan")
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
                }
            }
            .fileImporter(
                isPresented: $model.isPickingFolder,
                allowedContentTypes: [.folder]
            ) { result in
                Task { await model.handlePickedFolder(result) }
            }
            .safeAreaInset(edge: .bottom) {
                if playerModel.currentTrack != nil {
                    MiniPlayerBar()
                }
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
}

struct AlbumRow: View {
    let album: Album

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(path: album.artworkPath)
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(album.title).font(.body.weight(.semibold)).lineLimit(1)
                Text(album.artistName ?? "Artis tidak diketahui")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if album.isPartiallyOffline {
                Text("\(album.offlineCount)/\(album.trackCount)")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.vertical, 2)
    }
}

struct AlbumTracksView: View {
    let album: Album

    @Environment(LibraryViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        List {
            ForEach(Array(model.albumTracks.enumerated()), id: \.element.id) { index, track in
                TrackRow(
                    track: track,
                    index: track.trackNo ?? index + 1,
                    isCurrent: playerModel.currentTrack?.id == track.id
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    Task { await playerModel.play(tracks: model.albumTracks, startingAt: index) }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(album.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.selectAlbum(album.id) }
    }
}

struct TrackRow: View {
    let track: Track
    var index: Int?
    var isCurrent: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Text(index.map { String(format: "%02d", $0) } ?? "—")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    .lineLimit(1)
                Text(track.artistName ?? "Artis tidak diketahui")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            // Track hasil pencarian Internet Archive yang belum diunduh tetap
            // muncul di perpustakaan — ditandai, bukan disembunyikan.
            if !track.isOffline {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.secondary)
            }

            if track.durationMS > 0 {
                Text(TimeFormat.string(milliseconds: track.durationMS))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(track.isOffline ? 1 : 0.6)
    }
}

/// Sampul album dimuat dari path berkas di disk lewat `UIImage`, padanan iOS
/// untuk `NSImage` yang dipakai versi macOS.
struct ArtworkView: View {
    let path: String?

    var body: some View {
        Group {
            if let path, let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.accentColor.opacity(0.15)
                    Image(systemName: "music.note").foregroundStyle(Color.accentColor)
                }
            }
        }
    }
}

enum TimeFormat {
    static func string(milliseconds: Int) -> String {
        string(seconds: Double(milliseconds) / 1000)
    }

    static func string(seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}
