import SwiftUI
import DownloadKit

/// Antrian unduhan beserta kemajuannya.
struct DownloadsView: View {

    @Environment(DownloadsViewModel.self) private var model

    var body: some View {
        Group {
            if model.jobs.isEmpty {
                EmptyStateView(
                    icon: "arrow.down.circle",
                    title: "Antrian unduhan kosong",
                    message: "Cari sesuatu di Temukan, lalu unduh lagunya ke perpustakaan."
                )
            } else {
                list
            }
        }
        .background(Theme.Colors.canvas)
        .navigationTitle("Unduhan")
        .task { await model.reload() }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                header
                LazyVStack(spacing: Theme.Spacing.sm) {
                    ForEach(model.jobs) { job in
                        DownloadRow(job: job, progress: model.progress(for: job)) {
                            Task { await model.cancel(job) }
                        } onRetry: {
                            Task { await model.retryNow(job) }
                        }
                    }
                }
            }
            .padding(Theme.Spacing.lg)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Unduhan")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            Text(model.activeCount > 0
                 ? "\(model.activeCount) sedang berjalan · maksimal 2 bersamaan"
                 : "Tidak ada unduhan yang berjalan")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

struct DownloadRow: View {
    let job: DownloadJob
    let progress: Double
    let onCancel: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: statusIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.Colors.accent)
                    .frame(width: 20)

                VStack(alignment: .leading, spacing: 1) {
                    Text(job.displayTitle)
                        .font(Theme.Fonts.cardTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: Theme.Spacing.sm)

                if job.status == .failed {
                    Button(action: onRetry) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.Colors.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Coba lagi sekarang")
                }

                if job.status != .completed && job.status != .cancelled {
                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Batalkan")
                }
            }

            if job.status == .downloading || (job.status == .queued && progress > 0) {
                ProgressBar(value: progress)
            }
        }
        .padding(Theme.Spacing.md)
        .cardSurface(radius: Theme.Radius.tile)
    }

    private var statusIcon: String {
        switch job.status {
        case .queued:      "clock"
        case .downloading: "arrow.down.circle.fill"
        case .paused:      "pause.circle"
        case .completed:   "checkmark.circle.fill"
        case .failed:      "exclamationmark.triangle.fill"
        case .cancelled:   "xmark.circle"
        }
    }

    private var subtitle: String {
        switch job.status {
        case .queued:
            return "Menunggu giliran"
        case .downloading:
            guard let total = job.bytesTotal, total > 0 else { return "Mengunduh…" }
            let done = ByteCountFormatter.string(fromByteCount: job.bytesDone, countStyle: .file)
            let all = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            return "\(done) dari \(all)"
        case .paused:
            return "Dijeda"
        case .completed:
            return "Selesai · sudah masuk perpustakaan"
        case .failed:
            var text = job.errorMessage ?? "Gagal"
            if let retryAt = job.nextRetryAt, retryAt > Date() {
                let seconds = Int(retryAt.timeIntervalSinceNow)
                text += " · coba lagi dalam \(seconds) detik"
            } else if job.attempts >= job.maxAttempts {
                text += " · percobaan habis"
            }
            return text
        case .cancelled:
            return "Dibatalkan"
        }
    }
}

/// Bilah kemajuan yang menuruti tema.
struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Colors.textSecondary.opacity(0.18))
                Capsule()
                    .fill(Theme.Colors.accent)
                    .frame(width: geometry.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
    }
}
