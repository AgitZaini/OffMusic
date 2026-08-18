import SwiftUI
import LibraryKit

/// Daftar playlist — padanan `PlaylistView` macOS, ditata ulang sebagai
/// daftar-lalu-dorong (`NavigationLink`) alih-alih kolom-berdampingan yang
/// hanya masuk akal di layar lebar.
struct PlaylistView: View {

    @Environment(PlaylistViewModel.self) private var model
    @State private var showsNewPlaylist = false

    var body: some View {
        NavigationStack {
            Group {
                if model.playlists.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "Belum ada playlist",
                        message: "Buat playlist baru, lalu tambahkan lagu lewat tahan-tekan di perpustakaan.",
                        actionTitle: "Playlist baru",
                        action: { showsNewPlaylist = true }
                    )
                } else {
                    List {
                        ForEach(model.playlists) { playlist in
                            NavigationLink(value: playlist.id) {
                                PlaylistRow(playlist: playlist)
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                        .onDelete { indexSet in
                            let toDelete = indexSet.map { model.playlists[$0] }
                            Task { for playlist in toDelete { await model.delete(playlist) } }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Playlist")
            .navigationDestination(for: Int64.self) { playlistID in
                if let playlist = model.playlists.first(where: { $0.id == playlistID }) {
                    PlaylistDetailView(playlist: playlist)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsNewPlaylist = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showsNewPlaylist) {
                NewPlaylistSheet()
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
        .task { await model.load() }
    }
}

private struct PlaylistRow: View {
    let playlist: PlaylistStore.Playlist

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ZStack {
                Theme.Colors.artworkPlaceholder
                Image(systemName: "music.note.list")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary.opacity(0.7))
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Text("\(playlist.trackCount) lagu")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
        }
        .padding(Theme.Spacing.sm)
        .cardSurface(radius: Theme.Radius.row)
    }
}

/// Isi satu playlist, dengan seret-untuk-urutkan lewat `EditButton`.
struct PlaylistDetailView: View {
    let playlist: PlaylistStore.Playlist

    @Environment(PlaylistViewModel.self) private var model
    @Environment(PlayerViewModel.self) private var playerModel
    @State private var showsAddSongs = false

    /// Track yang belum diunduh tersembunyi dari layar ini — tapi tetap ada
    /// di `model.tracks` (playlist boleh menyimpan "keinginan" belum
    /// terunduh, cuma tidak ditampilkan atau diputar sampai terunduh).
    private var visibleTracks: [Track] { model.tracks.filter(\.isOffline) }

    var body: some View {
        Group {
            if visibleTracks.isEmpty {
                EmptyStateView(
                    icon: "plus.circle",
                    title: "Playlist masih kosong",
                    message: "Tambahkan lagu dari perpustakaan lewat tombol + di kanan atas.",
                    actionTitle: "Tambah lagu",
                    action: { showsAddSongs = true }
                )
            } else {
                List {
                    Section {
                        detailHeader
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { index, track in
                        TrackRow(
                            track: track,
                            index: index + 1,
                            isCurrent: playerModel.currentTrack?.id == track.id
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task { await playerModel.play(tracks: visibleTracks, selecting: track) }
                        }
                        .contextMenu {
                            Button("Keluarkan dari playlist", role: .destructive) {
                                Task { await model.remove(track) }
                            }
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                        .swipeActions {
                            Button("Keluarkan", role: .destructive) {
                                Task { await model.remove(track) }
                            }
                        }
                    }
                    .onMove { source, destination in
                        // `source`/`destination` dari SwiftUI mengacu ke posisi di
                        // `visibleTracks`, bukan `model.tracks` — harus diterjemahkan
                        // dulu, kalau tidak track yang bergeser bisa jadi salah begitu
                        // ada track belum diunduh yang tersembunyi di antaranya.
                        guard let visibleSource = source.first else { return }
                        let sourceTrack = visibleTracks[visibleSource]
                        guard let actualSource = model.tracks.firstIndex(where: { $0.id == sourceTrack.id })
                        else { return }

                        let actualDestination: Int
                        if destination < visibleTracks.count {
                            let destTrack = visibleTracks[destination]
                            actualDestination = model.tracks.firstIndex(where: { $0.id == destTrack.id })
                                ?? model.tracks.count
                        } else {
                            actualDestination = model.tracks.count
                        }

                        Task {
                            await model.move(from: IndexSet(integer: actualSource), to: actualDestination)
                        }
                    }
                    .onDelete { indexSet in
                        // `remove(_:)` bekerja lewat identitas track, bukan indeks,
                        // jadi tidak butuh terjemahan indeks seperti `onMove` di atas.
                        let tracksToRemove = indexSet.map { visibleTracks[$0] }
                        Task {
                            for track in tracksToRemove { await model.remove(track) }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .toolbar { EditButton() }
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showsAddSongs = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showsAddSongs) {
            AddSongsSheet(playlistID: playlist.id)
        }
        .task { await model.select(playlist.id) }
    }

    private var detailHeader: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                let totalMS = visibleTracks.reduce(0) { $0 + $1.durationMS }
                Text("\(visibleTracks.count) lagu · \(TimeFormat.string(milliseconds: totalMS))")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer()
            if !visibleTracks.isEmpty {
                PillButton(title: "Putar", systemImage: "play.fill") {
                    Task { await playerModel.play(tracks: visibleTracks, startingAt: 0) }
                }
            }
        }
        .padding(.vertical, Theme.Spacing.sm)
    }
}

private struct NewPlaylistSheet: View {
    @Environment(PlaylistViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            Form {
                TextField("Nama playlist", text: $model.newName)
            }
            .navigationTitle("Playlist Baru")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") {
                        model.newName = ""
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Buat") {
                        Task {
                            await model.create()
                            dismiss()
                        }
                    }
                    .disabled(model.newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

/// Pemilih lagu dari seluruh perpustakaan untuk ditambahkan ke satu playlist.
///
/// Jalur utama untuk mengisi playlist — tidak bergantung pada tahan-tekan di
/// layar lain, supaya selalu ada satu cara yang pasti berfungsi untuk
/// menambah lagu, terlepas dari layar mana pengguna mulai.
private struct AddSongsSheet: View {
    let playlistID: Int64

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlaylistViewModel.self) private var playlistModel
    @Environment(\.dismiss) private var dismiss

    @State private var tracks: [Track] = []

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "Belum ada lagu",
                        message: "Tambahkan folder musik dulu di tab Perpustakaan."
                    )
                } else {
                    List(tracks) { track in
                        Button {
                            Task { await playlistModel.add(track, to: playlistID) }
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(Theme.Fonts.cardTitle)
                                        .foregroundStyle(Theme.Colors.textPrimary)
                                        .lineLimit(1)
                                    Text(track.artistName ?? "Artis tidak diketahui")
                                        .font(Theme.Fonts.caption)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if playlistModel.tracks.contains(where: { $0.id == track.id }) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.Colors.accent)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Tambah Lagu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                }
            }
            .task {
                let all = (try? await libraryModel.allTracks()) ?? []
                tracks = all.filter(\.isOffline)
            }
        }
    }
}

/// Menu "Tambahkan ke playlist" untuk dipasang di baris lagu mana pun —
/// padanan `AddToPlaylistMenu` macOS, dipicu lewat tahan-tekan alih-alih klik
/// kanan.
struct AddToPlaylistMenu: View {
    let track: Track

    @Environment(PlaylistViewModel.self) private var playlistModel

    var body: some View {
        Menu("Tambahkan ke playlist", systemImage: "text.badge.plus") {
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
