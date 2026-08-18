import SwiftUI
import LibraryKit

/// Bilah mini player, diketuk untuk membuka layar sedang diputar penuh.
/// Gaya kartu membulat + aksen ungu yang sama dengan `MiniPlayerBar` macOS.
///
/// Tombol putar/jeda dan berikutnya sengaja **tidak** ikut di dalam `Button`
/// pembuka layar penuh — sebuah `Button` di dalam label `Button` lain tidak
/// bisa diandalkan menerima ketukannya sendiri di SwiftUI. Hanya bagian
/// sampul+judul yang jadi target ketuk untuk membuka `NowPlayingView`.
///
/// `showsNowPlaying` sengaja diteruskan dari luar (`RootView`), bukan
/// `@State` di sini — lihat komentar di `RootView.swift` soal kenapa.
struct MiniPlayerBar: View {

    @Environment(PlayerViewModel.self) private var model
    @Binding var showsNowPlaying: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm + 2) {
            Button {
                showsNowPlaying = true
            } label: {
                HStack(spacing: Theme.Spacing.sm + 2) {
                    ArtworkView(path: model.currentTrack?.artworkPath, cornerRadius: 8)
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.currentTrack?.title ?? "Tidak ada yang diputar")
                            .font(Theme.Fonts.cardTitle)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(1)
                        Text(model.currentTrack?.artistName ?? "—")
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer()

            CircleControl(
                systemImage: model.isPlaying ? "pause.fill" : "play.fill",
                size: 32,
                isFilled: true
            ) {
                Task { await model.playPause() }
            }

            CircleControl(systemImage: "forward.fill", size: 32) {
                Task { await model.next() }
            }
        }
        .padding(.horizontal, Theme.Spacing.sm + 2)
        .padding(.vertical, Theme.Spacing.xs + 2)
        .cardSurface(radius: Theme.Radius.tile)
        .padding(.horizontal, Theme.Spacing.sm)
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
            VStack(spacing: Theme.Spacing.lg) {
                if let track = model.currentTrack {
                    Spacer(minLength: 8)

                    ArtworkView(path: track.artworkPath)
                        .frame(width: 260, height: 260)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Theme.Colors.accent.opacity(0.3), lineWidth: 2))
                        .shadow(color: Theme.Colors.accent.opacity(0.25), radius: 20, y: 8)

                    VStack(spacing: 6) {
                        Text(track.title)
                            .font(Theme.Fonts.nowPlayingTitle)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                        Text(track.artistName ?? "Artis tidak diketahui")
                            .font(Theme.Fonts.sectionTitle)
                            .foregroundStyle(Theme.Colors.accent)
                        if let album = track.albumTitle {
                            Text(album)
                                .font(Theme.Fonts.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                    .padding(.horizontal)

                    scrubber

                    transport

                    attribution(for: track)

                    Spacer()
                } else {
                    Spacer()
                    Text("Tidak ada yang diputar")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Spacer()
                }
            }
            .padding()
            .background(Theme.Colors.canvas)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tutup") { dismiss() }
                        .tint(Theme.Colors.accent)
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
            .tint(Theme.Colors.accent)

            HStack {
                Text(TimeFormat.string(seconds: model.displayPosition))
                Spacer()
                Text(TimeFormat.string(seconds: model.durationSeconds))
            }
            .font(Theme.Fonts.monoTime)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var transport: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Button {
                Task { await model.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(model.isShuffled ? Theme.Colors.accent : Theme.Colors.textPrimary)
            }

            Button {
                Task { await model.previous() }
            } label: {
                Image(systemName: "backward.fill").font(.title2)
            }
            .foregroundStyle(Theme.Colors.textPrimary)

            CircleControl(
                systemImage: model.isPlaying ? "pause.fill" : "play.fill",
                size: 64,
                isFilled: true
            ) {
                Task { await model.playPause() }
            }

            Button {
                Task { await model.next() }
            } label: {
                Image(systemName: "forward.fill").font(.title2)
            }
            .foregroundStyle(Theme.Colors.textPrimary)

            Button {
                Task { await model.cycleRepeatMode() }
            } label: {
                Image(systemName: model.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle(model.repeatMode != .off ? Theme.Colors.accent : Theme.Colors.textPrimary)
            }
        }
    }

    /// Lisensi CC-BY mewajibkan atribusi — kredit artis dan tautan sumber
    /// wajib tampil di layar detail track, bukan formalitas yang bisa ditunda.
    @ViewBuilder
    private func attribution(for track: Track) -> some View {
        if let attribution = track.attribution, !attribution.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label(track.license ?? "Lisensi tidak diketahui", systemImage: "creativecommons")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.accent)
                Text(attribution)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.sm)
            .cardSurface(radius: Theme.Radius.row)
        }
    }
}
