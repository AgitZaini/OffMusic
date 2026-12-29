import SwiftUI
import LibraryKit

/// Satu baris lagu. Dipakai ulang di detail album, hasil pencarian, dan antrian.
struct TrackRow: View {
    let track: Track
    var index: Int?
    var isCurrent = false
    var showsCover = true
    let onPlay: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            leading
            if showsCover {
                ArtworkView(path: track.artworkPath, albumID: track.albumID, cornerRadius: 8)
                    .frame(width: 40, height: 40)
            }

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

            if showsCover, track.isOffline, let album = track.albumTitle {
                Text(album).font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: 170, alignment: .leading)
                    .layoutPriority(-1)
            }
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
        .onTapGesture(count: 2) { if track.isOffline { onPlay() } }
        .onHover { isHovering = $0 }
        .opacity(track.isOffline ? 1 : 0.72)
        .contextMenu {
            Button("Putar", action: onPlay).disabled(!track.isOffline)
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
            if isHovering && track.isOffline {
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Putar \(track.title)")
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
                onPlay: {
                    Task {
                        let offline = libraryModel.albumTracks.filter(\.isOffline)
                        await playerModel.play(tracks: offline, startingAt: 0)
                    }
                },
                onShuffle: {
                    Task { await playerModel.shuffle(tracks: libraryModel.albumTracks) }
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
                        isCurrent: playerModel.currentTrack?.id == track.id,
                        showsCover: false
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
            ArtworkView(path: album.artworkPath, albumID: album.id, cornerRadius: Theme.Radius.tile)
                .frame(width: 148, height: 148)
                .shadow(color: Theme.ink.opacity(0.17), radius: 8, y: 5)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(album.title)
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(2)

                Text(album.artistName ?? "Artis tidak diketahui")
                    .font(Theme.Fonts.sectionTitle)
                    .foregroundStyle(Theme.Colors.accent)
                    .lineLimit(1)

                Text(subtitle)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)

                Spacer(minLength: Theme.Spacing.sm)

                if album.offlineCount > 0 {
                    HStack(spacing: Theme.Spacing.sm) {
                        PillButton(title: "Putar", systemImage: "play.fill", action: onPlay)
                        if album.offlineCount > 1 {
                            PillButton(title: "Acak", systemImage: "shuffle",
                                       isProminent: false, action: onShuffle)
                        }
                    }
                } else {
                    StatusBadge(text: "Belum diunduh", systemImage: "arrow.down.circle")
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
        .frame(height: 210)
        .background(Theme.Colors.surface)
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
                    message: "Tambahkan folder musik atau pilih berkas audio dari Mac.",
                    actionTitle: "Tambah folder",
                    action: { Task { await libraryModel.addFolder() } }
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        SectionHeader("Semua Lagu").padding(.bottom, 10)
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
        .task(id: libraryModel.revision) { await reload() }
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
                        SectionHeader("Hasil pencarian").padding(.bottom, 10)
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
                        SectionHeader("Berikutnya").padding(.bottom, 10)
                        ForEach(Array(playerModel.upNext.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, index: index + 1) {
                                Task { await playerModel.playUpcoming(track) }
                            }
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
