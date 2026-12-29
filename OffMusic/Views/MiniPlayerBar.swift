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
                Spacer(minLength: 0)
                transport
                Spacer(minLength: 0)
                trailing
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .background(Theme.Colors.surfaceRaised.shadow(color: Theme.ink.opacity(0.08), radius: 12, y: -3))
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.Colors.separator).frame(height: 1)
        }
    }

    // MARK: - Bagian

    private var nowPlayingLabel: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ArtworkView(path: playerModel.currentTrack?.artworkPath, albumID: playerModel.currentTrack?.albumID,
                        cornerRadius: Theme.Radius.row)
                .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(playerModel.currentTrack?.title ?? "Belum ada lagu")
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)

                Text(playerModel.currentTrack?.artistName ?? "Pilih lagu untuk memulai")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 218, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isNowPlayingOpen = true }
    }

    private var transport: some View {
        VStack(spacing: Theme.Spacing.xs) {
            TransportControls(compact: true)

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
            .disabled(playerModel.currentTrack == nil)
        }
    }

    private var trailing: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: playerModel.volume > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.Colors.textSecondary)

            VolumeSlider(value: Binding(
                get: { playerModel.volume },
                set: { playerModel.volume = $0 }
            ))

            CircleControl(
                systemImage: "sidebar.right",
                size: 28,
                isActive: isNowPlayingOpen,
                help: "Panel sedang diputar"
            ) {
                isNowPlayingOpen.toggle()
            }
        }
        .frame(width: 218, alignment: .trailing)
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
