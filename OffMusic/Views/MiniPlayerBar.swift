import SwiftUI
import LibraryKit

/// Mini player yang selalu menempel di bawah jendela.
struct MiniPlayerBar: View {

    @Environment(PlayerViewModel.self) private var playerModel
    @Binding var isNowPlayingOpen: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let notice = playerModel.notice {
                noticeBar(notice)
            }

            HStack(spacing: Theme.Spacing.md) {
                nowPlayingLabel
                Spacer(minLength: Theme.Spacing.md)
                transport
                Spacer(minLength: Theme.Spacing.md)
                trailing
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
        }
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.Colors.separator).frame(height: 1)
        }
    }

    // MARK: - Bagian

    private var nowPlayingLabel: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ArtworkView(path: playerModel.currentTrack?.artworkPath, cornerRadius: Theme.Radius.row)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 1) {
                Text(playerModel.currentTrack?.title ?? "Tidak ada yang diputar")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)

                Text(playerModel.currentTrack?.artistName ?? "—")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 230, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isNowPlayingOpen = true }
    }

    private var transport: some View {
        VStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.sm) {
                CircleControl(systemImage: "backward.fill", size: 28, help: "Sebelumnya") {
                    Task { await playerModel.previous() }
                }
                CircleControl(
                    systemImage: playerModel.isPlaying ? "pause.fill" : "play.fill",
                    size: 38,
                    isFilled: true,
                    help: playerModel.isPlaying ? "Jeda" : "Putar"
                ) {
                    Task { await playerModel.playPause() }
                }
                CircleControl(systemImage: "forward.fill", size: 28, help: "Berikutnya") {
                    Task { await playerModel.next() }
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Text(TimeFormat.string(seconds: playerModel.displayPosition))
                ScrubBar(
                    progress: playerModel.progress,
                    onScrub: { fraction in
                        playerModel.beginScrub(to: fraction * playerModel.durationSeconds)
                    },
                    onCommit: { Task { await playerModel.endScrub() } }
                )
                .frame(height: 12)
                Text(TimeFormat.string(seconds: playerModel.durationSeconds))
            }
            .font(Theme.Fonts.monoTime)
            .foregroundStyle(Theme.Colors.textSecondary)
            .frame(maxWidth: 420)
        }
    }

    private var trailing: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 10))
                .foregroundStyle(Theme.Colors.textSecondary)

            VolumeSlider(value: Binding(
                get: { playerModel.volume },
                set: { playerModel.volume = $0 }
            ))

            CircleControl(
                systemImage: "quote.bubble",
                size: 28,
                isActive: isNowPlayingOpen,
                help: "Panel sedang diputar"
            ) {
                isNowPlayingOpen.toggle()
            }
        }
        .frame(width: 200, alignment: .trailing)
    }

    private func noticeBar(_ notice: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
            Text(notice)
                .font(Theme.Fonts.caption)
                .lineLimit(2)
            Spacer()
            Button { playerModel.dismissNotice() } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Theme.Colors.accent)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.Colors.accentSoft)
    }
}
