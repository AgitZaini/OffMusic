import SwiftUI
import LibraryKit

/// Panel "sedang diputar" di sisi kanan.
///
/// Bentuknya mengikuti referensi desain: sampul bundar dengan cincin bercahaya,
/// judul dan artis di bawahnya, lalu deretan kendali transport. Di macOS ia
/// menempel sebagai panel, bukan layar penuh seperti di ponsel.
struct NowPlayingPanel: View {

    @Environment(PlayerViewModel.self) private var playerModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            titleBar
            if let track = playerModel.currentTrack {
                artwork(for: track)
                titles(for: track)
                scrubber
                TransportControls(compact: false)
                attribution(for: track)
            } else {
                EmptyStateView(icon: "music.note", title: "Belum ada lagu",
                               message: "Pilih lagu dari perpustakaan untuk memulai.")
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity)
    }

    /// Judul ditaruh di lapisan terpisah, bukan di antara dua `Spacer`, supaya
    /// benar-benar di tengah panel — kalau ikut arus HStack, lebar tombol tutup
    /// menggesernya ke samping.
    private var titleBar: some View {
        Text("Sedang Diputar")
            .font(Theme.Fonts.sectionTitle)
            .foregroundStyle(Theme.Colors.textPrimary)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) {
                Button(action: onClose) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(Theme.Colors.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Tutup panel")
            }
    }

    private func artwork(for track: Track) -> some View {
        ZStack {
            Circle()
                .fill(Theme.Colors.accentSoft)
                .blur(radius: 18)
                .padding(-6)

            ArtworkView(path: track.artworkPath, albumID: track.albumID, cornerRadius: 999)
                .frame(width: 208, height: 208)
                .overlay(
                    Circle().strokeBorder(Theme.Colors.accent.opacity(0.35), lineWidth: 2)
                )
                .shadow(color: Theme.Colors.accent.opacity(0.25), radius: 22, y: 8)
        }
        .frame(height: 220)
        .padding(.top, Theme.Spacing.sm)
    }

    private func titles(for track: Track) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(track.title)
                .font(Theme.Fonts.nowPlayingTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)

            Text(track.artistName ?? "Artis tidak diketahui")
                .font(Theme.Fonts.sectionTitle)
                .foregroundStyle(Theme.Colors.accent)
                .lineLimit(1)

            if let album = track.albumTitle {
                Text(album)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var scrubber: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ScrubBar(
                progress: playerModel.progress,
                onScrub: { fraction in
                    playerModel.beginScrub(to: fraction * playerModel.durationSeconds)
                },
                onCommit: {
                    Task { await playerModel.endScrub() }
                }
            )
            .frame(height: 14)

            HStack {
                Text(TimeFormat.string(seconds: playerModel.displayPosition))
                Spacer()
                Text(TimeFormat.string(seconds: playerModel.durationSeconds))
            }
            .font(Theme.Fonts.monoTime)
            .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// Lisensi CC-BY mewajibkan atribusi, dan kewajiban itu tidak bisa ditunda
    /// ke "nanti" — kredit artis dan tautan ke sumbernya wajib tampil di layar
    /// detail track.
    @ViewBuilder
    private func attribution(for track: Track) -> some View {
        if let attribution = track.attribution, !attribution.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11, weight: .semibold))
                    Text(track.license ?? "Lisensi tidak diketahui")
                        .font(Theme.Fonts.caption)
                }
                .foregroundStyle(Theme.Colors.accent)

                Text(PlayerViewModel.credit(attribution))
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.sm + 2)
            .background(Theme.Colors.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        }
    }
}

struct TransportControls: View {
    let compact: Bool
    @Environment(PlayerViewModel.self) private var playerModel

    var body: some View {
        HStack(spacing: compact ? 12 : 16) {
            CircleControl(
                systemImage: "shuffle",
                isActive: playerModel.isShuffled,
                help: "Acak"
            ) {
                Task { await playerModel.toggleShuffle() }
            }

            CircleControl(systemImage: "backward.fill", help: "Sebelumnya") {
                Task { await playerModel.previous() }
            }

            CircleControl(
                systemImage: playerModel.isPlaying ? "pause.fill" : "play.fill",
                size: compact ? 39 : 56,
                isFilled: true,
                help: playerModel.isPlaying ? "Jeda" : "Putar"
            ) {
                Task { await playerModel.playPause() }
            }

            CircleControl(systemImage: "forward.fill", help: "Berikutnya") {
                Task { await playerModel.next() }
            }

            CircleControl(
                systemImage: playerModel.repeatMode == .one ? "repeat.1" : "repeat",
                isActive: playerModel.repeatMode != .off,
                help: "Ulangi"
            ) {
                Task { await playerModel.cycleRepeatMode() }
            }
        }
    }
}

/// Bilah posisi yang bisa digeser.
struct ScrubBar: View {
    let progress: Double
    let onScrub: (Double) -> Void
    let onCommit: () -> Void

    @State private var isHovering = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let knobX = width * min(1, max(0, progress))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Colors.textSecondary.opacity(0.22))
                    .frame(height: 4)

                Capsule()
                    .fill(Theme.Colors.accent)
                    .frame(width: knobX, height: 4)

                Circle()
                    .fill(Theme.Colors.accent)
                    .frame(width: isHovering ? 12 : 9, height: isHovering ? 12 : 9)
                    .offset(x: knobX - (isHovering ? 6 : 4.5))
            }
            .frame(height: geometry.size.height, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        onScrub(min(1, max(0, value.location.x / width)))
                    }
                    .onEnded { _ in onCommit() }
            )
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
        }
    }
}
