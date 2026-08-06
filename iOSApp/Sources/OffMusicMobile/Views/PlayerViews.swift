import SwiftUI
import LibraryKit

/// Bilah mini player, diketuk untuk membuka layar sedang diputar penuh.
struct MiniPlayerBar: View {

    @Environment(PlayerViewModel.self) private var model
    @State private var showsNowPlaying = false

    var body: some View {
        Button {
            showsNowPlaying = true
        } label: {
            HStack(spacing: 12) {
                ArtworkView(path: model.currentTrack?.artworkPath)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(model.currentTrack?.title ?? "Tidak ada yang diputar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(model.currentTrack?.artistName ?? "—")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    Task { await model.playPause() }
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await model.next() }
                } label: {
                    Image(systemName: "forward.fill")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingView()
        }
    }
}

/// Layar sedang diputar penuh — sampul bundar, judul, scrubber, transport.
/// Bentuknya mengikuti referensi desain mobile: ini justru tempat aslinya,
/// beda dengan panel sisi di macOS.
struct NowPlayingView: View {

    @Environment(PlayerViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let track = model.currentTrack {
                    Spacer(minLength: 8)

                    ArtworkView(path: track.artworkPath)
                        .frame(width: 260, height: 260)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.accentColor.opacity(0.3), lineWidth: 2))
                        .shadow(color: Color.accentColor.opacity(0.25), radius: 20, y: 8)

                    VStack(spacing: 6) {
                        Text(track.title)
                            .font(.title2.weight(.bold))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(track.artistName ?? "Artis tidak diketahui")
                            .font(.headline)
                            .foregroundStyle(Color.accentColor)
                        if let album = track.albumTitle {
                            Text(album).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal)

                    scrubber

                    transport

                    attribution(for: track)

                    Spacer()
                } else {
                    Spacer()
                    Text("Tidak ada yang diputar").foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tutup") { dismiss() }
                }
            }
        }
    }

    private var scrubber: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { model.displayPosition },
                    set: { model.beginScrub(to: $0) }
                ),
                in: 0...max(model.durationSeconds, 1),
                onEditingChanged: { editing in
                    if !editing { Task { await model.endScrub() } }
                }
            )
            .tint(Color.accentColor)

            HStack {
                Text(TimeFormat.string(seconds: model.displayPosition))
                Spacer()
                Text(TimeFormat.string(seconds: model.durationSeconds))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        HStack(spacing: 32) {
            Button {
                Task { await model.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(model.isShuffled ? Color.accentColor : .primary)
            }

            Button {
                Task { await model.previous() }
            } label: {
                Image(systemName: "backward.fill").font(.title2)
            }

            Button {
                Task { await model.playPause() }
            } label: {
                Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 56))
            }

            Button {
                Task { await model.next() }
            } label: {
                Image(systemName: "forward.fill").font(.title2)
            }

            Button {
                Task { await model.cycleRepeatMode() }
            } label: {
                Image(systemName: model.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(model.repeatMode != .off ? Color.accentColor : .primary)
            }
        }
        .foregroundStyle(.primary)
    }

    /// Lisensi CC-BY mewajibkan atribusi — kredit artis dan tautan sumber
    /// wajib tampil di layar detail track, bukan formalitas yang bisa ditunda.
    @ViewBuilder
    private func attribution(for track: Track) -> some View {
        if let attribution = track.attribution, !attribution.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label(track.license ?? "Lisensi tidak diketahui", systemImage: "creativecommons")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                Text(attribution)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
