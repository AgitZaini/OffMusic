import SwiftUI
import DownloadKit

/// Antrian unduhan beserta kemajuannya — padanan `DownloadsView` macOS.
struct DownloadsView: View {

    @Environment(DownloadsViewModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if model.jobs.isEmpty {
                    EmptyStateView(
                        icon: "arrow.down.circle",
                        title: "Antrian unduhan kosong",
                        message: "Cari sesuatu di Temukan, lalu unduh lagunya ke perpustakaan."
                    )
                } else {
                    List {
                        Text(model.activeCount > 0
                             ? "\(model.activeCount) sedang berjalan · maksimal 2 bersamaan"
                             : "Tidak ada unduhan yang berjalan")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        ForEach(model.jobs) { job in
                            DownloadRow(job: job, progress: model.progress(for: job)) {
                                Task { await model.cancel(job) }
                            } onRetry: {
                                Task { await model.retryNow(job) }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Unduhan")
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
            .task { await model.reload() }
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
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Colors.accent)
                    }
                    .buttonStyle(.plain)
                }

                if job.status != .completed && job.status != .cancelled {
                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .buttonStyle(.plain)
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
