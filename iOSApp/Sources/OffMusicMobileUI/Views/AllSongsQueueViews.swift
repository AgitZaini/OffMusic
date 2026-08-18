import SwiftUI
import LibraryKit

/// Semua lagu di perpustakaan, satu daftar panjang — padanan `AllSongsView`
/// macOS.
struct AllSongsView: View {

    @Environment(LibraryViewModel.self) private var libraryModel
    @Environment(PlayerViewModel.self) private var playerModel

    @State private var tracks: [Track] = []

    var body: some View {
        NavigationStack {
            Group {
                if tracks.isEmpty {
                    EmptyStateView(
                        icon: "music.note.list",
                        title: "Belum ada lagu",
                        message: "Tambahkan folder musik supaya OffMusic bisa memindainya."
                    )
                } else {
                    List {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: index + 1,
                                isCurrent: playerModel.currentTrack?.id == track.id
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Task { await playerModel.play(tracks: tracks, selecting: track) }
                            }
                            .contextMenu {
                                AddToPlaylistMenu(track: track)
                                Button("Hapus dari perangkat", role: .destructive) {
                                    Task {
                                        await libraryModel.delete(track)
                                        tracks.removeAll { $0.id == track.id }
                                    }
                                }
                            }
                            .swipeActions {
                                Button("Hapus", role: .destructive) {
                                    Task {
                                        await libraryModel.delete(track)
                                        tracks.removeAll { $0.id == track.id }
                                    }
                                }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Semua Lagu")
            .task { await reload() }
        }
    }

    private func reload() async {
        let all = (try? await libraryModel.allTracks()) ?? []
        tracks = all.filter(\.isOffline)
    }
}

/// Antrian yang sedang berjalan — padanan `QueueView` macOS.
struct QueueView: View {

    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        NavigationStack {
            Group {
                if playerModel.upNext.isEmpty {
                    EmptyStateView(
                        icon: "list.bullet.indent",
                        title: "Antrian kosong",
                        message: "Putar sebuah album atau lagu, dan sisanya akan muncul di sini."
                    )
                } else {
                    List {
                        ForEach(Array(playerModel.upNext.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, index: index + 1)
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
            .background(Theme.Colors.canvas)
            .navigationTitle("Antrian")
        }
    }
}
