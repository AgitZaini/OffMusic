import SwiftUI
import LibraryKit

/// Satu baris lagu. Dipakai ulang di detail album, hasil pencarian, dan antrian.
struct TrackRow: View {
    let track: Track
    var index: Int?
    var isCurrent = false
    let onPlay: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            leading

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(isCurrent ? Theme.Colors.accent : Theme.Colors.textPrimary)
                    .lineLimit(1)

                Text(track.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Spacing.sm)

            // Track hasil pencarian Internet Archive yang belum diunduh tetap
            // muncul di perpustakaan — ditandai, bukan disembunyikan.
            if !track.isOffline {
                StatusBadge(text: "Belum diunduh", systemImage: "arrow.down.circle")
            }

            if track.durationMS > 0 {
                Text(TimeFormat.string(milliseconds: track.durationMS))
                    .font(Theme.Fonts.monoTime)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(rowBackground)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onPlay)
        .onHover { isHovering = $0 }
        .opacity(track.isOffline ? 1 : 0.72)
        .contextMenu {
            Button("Putar", action: onPlay)
            AddToPlaylistMenu(track: track)
        }
    }

    private var rowBackground: Color {
        if isCurrent { return Theme.Colors.accentSoft }
        return isHovering ? Theme.Colors.surfaceRaised : .clear
    }

    @ViewBuilder
    private var leading: some View {
        ZStack {
            if isHovering {
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .buttonStyle(.plain)
            } else if isCurrent {
                Image(systemName: "waveform")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.Colors.accent)
            } else if let index {
                Text(String(format: "%02d", index))
                    .font(Theme.Fonts.monoTime)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .frame(width: 22)
    }
}

/// Isi album, ditampilkan sebagai lembar.
struct AlbumDetailView: View {

    let album: Album

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            AlbumDetailHeader(
                album: album,
                onPlay: { Task { await playAll(from: 0) } },
                onShuffle: {
                    Task {
                        await playerModel.toggleShuffle()
                        await playAll(from: 0)
                    }
                },
                onClose: { dismiss() }
            )
            Divider().overlay(Theme.Colors.separator)
            trackList
        }
        .frame(width: 620, height: 560)
        .background(Theme.Colors.canvas)
    }

    private var trackList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(Array(libraryModel.albumTracks.enumerated()), id: \.element.id) { index, track in
                    TrackRow(
                        track: track,
                        index: track.trackNo ?? index + 1,
                        isCurrent: playerModel.currentTrack?.id == track.id
                    ) {
                        Task { await playAll(from: index) }
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
    }

    private func playAll(from index: Int) async {
        await playerModel.play(tracks: libraryModel.albumTracks, startingAt: index)
    }
}

/// Kepala lembar detail album. Dipisah supaya bisa dirender sendiri oleh mode
/// potret tampilan.
struct AlbumDetailHeader: View {
    let album: Album
    let onPlay: () -> Void
    let onShuffle: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.lg) {
            ArtworkView(path: album.artworkPath, cornerRadius: Theme.Radius.card)
                .frame(width: 148, height: 148)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(album.title)
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)

                Text(album.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.sectionTitle)
                    .foregroundStyle(Theme.Colors.accent)

                Text(subtitle)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)

                Spacer(minLength: Theme.Spacing.sm)

                HStack(spacing: Theme.Spacing.sm) {
                    PillButton(title: "Putar", systemImage: "play.fill", action: onPlay)
                    PillButton(title: "Acak", systemImage: "shuffle",
                               isProminent: false, action: onShuffle)
                }
            }

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(Theme.Spacing.lg)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let year = album.year { parts.append(String(year)) }
        parts.append("\(album.trackCount) lagu")
        parts.append(TimeFormat.string(milliseconds: album.totalDurationMS))
        if album.isPartiallyOffline {
            parts.append("\(album.offlineCount) tersedia offline")
        }
        return parts.joined(separator: " · ")
    }
}

/// Semua lagu di perpustakaan, satu daftar panjang.
struct AllSongsView: View {

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel

    @State private var tracks: [Track] = []

    var body: some View {
        Group {
            if tracks.isEmpty {
                EmptyStateView(
                    icon: "music.note.list",
                    title: "Belum ada lagu",
                    message: "Tambahkan folder musik supaya OffMusic bisa memindainya."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: index + 1,
                                isCurrent: playerModel.currentTrack?.id == track.id
                            ) {
                                Task { await playerModel.play(tracks: tracks, startingAt: index) }
                            }
                        }
                    }
                    .padding(Theme.Spacing.md)
                }
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Semua Lagu")
        .task { await reload() }
    }

    private func reload() async {
        tracks = (try? await libraryModel.allTracks()) ?? []
    }
}

/// Hasil pencarian FTS5.
struct SearchResultsView: View {

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        Group {
            if libraryModel.searchResults.isEmpty {
                EmptyStateView(
                    icon: "magnifyingglass",
                    title: "Tidak ada hasil",
                    message: "Coba kata kunci lain. Pencarian mencakup judul, artis, dan album."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(libraryModel.searchResults.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                isCurrent: playerModel.currentTrack?.id == track.id
                            ) {
                                Task {
                                    await playerModel.play(
                                        tracks: libraryModel.searchResults, startingAt: index
                                    )
                                }
                            }
                        }
                    }
                    .padding(Theme.Spacing.md)
                }
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Pencarian")
    }
}

/// Antrian yang sedang berjalan.
struct QueueView: View {

    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        Group {
            if playerModel.upNext.isEmpty {
                EmptyStateView(
                    icon: "list.bullet.indent",
                    title: "Antrian kosong",
                    message: "Putar sebuah album atau lagu, dan sisanya akan muncul di sini."
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(playerModel.upNext.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, index: index + 1) {}
                        }
                    }
                    .padding(Theme.Spacing.md)
                }
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Antrian")
    }
}
