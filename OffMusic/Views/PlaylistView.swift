import SwiftUI
import LibraryKit

/// Playlist: daftar di kiri, isinya di kanan.
struct PlaylistView: View {

    @Environment(PlaylistViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        HStack(spacing: 0) {
            playlistList
            Divider().overlay(Theme.Colors.separator)
            detail
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Playlist")
        .task { await model.load() }
    }

    // MARK: - Daftar playlist

    private var playlistList: some View {
        @Bindable var model = model

        return VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Playlist")
                    .font(Theme.Fonts.sectionTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button {
                    model.isCreating = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .buttonStyle(.plain)
                .help("Playlist baru")
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.top, Theme.Spacing.md)

            if model.isCreating {
                TextField("Nama playlist", text: $model.newName)
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.body)
                    .padding(.horizontal, Theme.Spacing.sm + 2)
                    .padding(.vertical, Theme.Spacing.sm)
                    .background(Theme.Colors.surfaceRaised, in: Capsule())
                    .padding(.horizontal, Theme.Spacing.md)
                    .onSubmit { Task { await model.create() } }
            }

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(model.playlists) { playlist in
                        playlistRow(playlist)
                    }
                }
                .padding(.horizontal, Theme.Spacing.sm)
            }

            Spacer()
        }
        .frame(width: 240)
    }

    private func playlistRow(_ playlist: PlaylistStore.Playlist) -> some View {
        Button {
            Task { await model.select(playlist.id) }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(playlist.name)
                        .font(Theme.Fonts.cardTitle)
                        .lineLimit(1)
                    Text("\(playlist.trackCount) lagu")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, Theme.Spacing.sm + 2)
            .padding(.vertical, Theme.Spacing.sm)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(model.selectedID == playlist.id ? Theme.Colors.accentSoft : .clear)
            )
            .foregroundStyle(
                model.selectedID == playlist.id ? Theme.Colors.accent : Theme.Colors.textPrimary
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Hapus playlist", role: .destructive) {
                Task { await model.delete(playlist) }
            }
        }
    }

    // MARK: - Isi playlist

    @ViewBuilder
    private var detail: some View {
        if let playlist = model.selected {
            VStack(alignment: .leading, spacing: 0) {
                detailHeader(playlist)
                Divider().overlay(Theme.Colors.separator)

                if model.tracks.isEmpty {
                    EmptyStateView(
                        icon: "plus.circle",
                        title: "Playlist masih kosong",
                        message: "Klik kanan sebuah lagu di perpustakaan, lalu pilih playlist ini."
                    )
                } else {
                    trackList
                }
            }
        } else {
            EmptyStateView(
                icon: "music.note.list",
                title: "Belum ada playlist",
                message: "Buat playlist baru lewat tombol + di sebelah kiri."
            )
        }
    }

    private func detailHeader(_ playlist: PlaylistStore.Playlist) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(playlist.name)
                    .font(Theme.Fonts.screenTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text("\(playlist.trackCount) lagu · \(TimeFormat.string(milliseconds: playlist.totalDurationMS))")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Spacer()

            if !model.tracks.isEmpty {
                PillButton(title: "Putar", systemImage: "play.fill") {
                    Task { await playerModel.play(tracks: model.tracks, startingAt: 0) }
                }
            }
        }
        .padding(Theme.Spacing.lg)
    }

    /// `List` dengan `onMove` — reorder lewat seret, dan hanya satu baris yang
    /// ditulis ke database berkat posisi bertipe REAL.
    private var trackList: some View {
        List {
            ForEach(Array(model.tracks.enumerated()), id: \.element.id) { index, track in
                TrackRow(
                    track: track,
                    index: index + 1,
                    isCurrent: playerModel.currentTrack?.id == track.id
                ) {
                    Task { await playerModel.play(tracks: model.tracks, startingAt: index) }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .contextMenu {
                    Button("Keluarkan dari playlist", role: .destructive) {
                        Task { await model.remove(track) }
                    }
                }
            }
            .onMove { source, destination in
                Task { await model.move(from: source, to: destination) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.canvas)
    }
}

/// Menu "Tambahkan ke playlist" untuk dipasang di baris lagu mana pun.
struct AddToPlaylistMenu: View {
    let track: Track

    @Environment(PlaylistViewModel.self) private var playlistModel

    var body: some View {
        Menu("Tambahkan ke playlist") {
            if playlistModel.playlists.isEmpty {
                Text("Belum ada playlist")
            } else {
                ForEach(playlistModel.playlists) { playlist in
                    Button(playlist.name) {
                        Task { await playlistModel.add(track, to: playlist.id) }
                    }
                }
            }
        }
    }
}
