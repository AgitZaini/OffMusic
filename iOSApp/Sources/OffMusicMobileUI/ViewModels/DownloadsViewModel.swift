import Foundation
import Observation
import DownloadKit

/// Daftar antrian unduhan beserta kemajuannya.
@MainActor
@Observable
public final class DownloadsViewModel {

    private let environment: AppEnvironment

    private(set) var jobs: [DownloadJob] = []
    private(set) var errorMessage: String?

    /// Kemajuan terbaru per pekerjaan, ditarik dari kejadian pengelola.
    ///
    /// Disimpan terpisah dari `jobs` supaya bilah kemajuan bisa bergerak halus
    /// tanpa membaca ulang seluruh antrian dari database setiap beberapa
    /// kilobyte.
    private(set) var liveProgress: [Int64: Double] = [:]

    var activeCount: Int {
        jobs.filter { $0.isActive }.count
    }

    private final class TaskBox: @unchecked Sendable {
        var events: Task<Void, Never>?
        var refresh: Task<Void, Never>?
        func cancelAll() {
            events?.cancel()
            refresh?.cancel()
        }
    }
    private let tasks = TaskBox()

    public init(environment: AppEnvironment) {
        self.environment = environment
    }

    deinit { tasks.cancelAll() }

    public func start() {
        guard tasks.events == nil else { return }

        tasks.events = Task { [weak self] in
            guard let self else { return }
            for await event in self.environment.downloadManager.events {
                guard !Task.isCancelled else { return }
                await self.handle(event)
            }
        }

        // Antrian dibaca ulang berkala untuk menangkap perubahan status yang
        // tidak punya kejadian sendiri, misalnya jadwal percobaan ulang.
        tasks.refresh = Task { [weak self] in
            while !Task.isCancelled {
                await self?.reload()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func reload() async {
        do {
            jobs = try await environment.downloads.allJobs()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handle(_ event: DownloadManager.Event) async {
        switch event {
        case .progress(let jobID, let bytesDone, let bytesTotal):
            if let bytesTotal, bytesTotal > 0 {
                liveProgress[jobID] = min(1, Double(bytesDone) / Double(bytesTotal))
            }
        case .started:
            await reload()
        case .finished(let jobID, _):
            liveProgress[jobID] = 1
            await reload()
        case .failed(let jobID, _, _):
            liveProgress[jobID] = nil
            await reload()
        }
    }

    func progress(for job: DownloadJob) -> Double {
        liveProgress[job.id] ?? job.progress
    }

    func cancel(_ job: DownloadJob) async {
        do {
            try await environment.downloads.cancel(id: job.id)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Mencoba lagi sekarang, tanpa menunggu jadwal backoff-nya.
    func retryNow(_ job: DownloadJob) async {
        do {
            try await environment.downloads.setStatus(id: job.id, .queued)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissError() { errorMessage = nil }
}
