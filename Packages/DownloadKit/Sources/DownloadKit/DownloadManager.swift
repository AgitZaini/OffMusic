import Foundation
import LibraryKit
import ArchiveKit

/// Menjalankan antrian unduhan.
public actor DownloadManager {

    /// Dibatasi dua unduhan bersamaan. Internet Archive lambat merespons kalau
    /// dibanjiri, dan ini organisasi nirlaba — bukan batas teknis, tapi batas
    /// kesopanan.
    public static let defaultConcurrency = 2

    public enum Event: Sendable {
        case started(DownloadJob)
        case progress(jobID: Int64, bytesDone: Int64, bytesTotal: Int64?)
        case finished(jobID: Int64, trackID: Int64?)
        case failed(jobID: Int64, reason: String, willRetry: Bool)
    }

    public struct Summary: Sendable, Equatable {
        public var completed = 0
        public var failed = 0
        public var permanentlyFailed = 0

        public var didWork: Bool { completed + failed + permanentlyFailed > 0 }
    }

    private let store: DownloadStore
    private let downloader: Downloader
    private let maxConcurrent: Int

    private var isRunning = false

    private var eventContinuation: AsyncStream<Event>.Continuation?
    public nonisolated let events: AsyncStream<Event>

    public init(
        store: DownloadStore,
        downloader: Downloader = Downloader(),
        maxConcurrent: Int = DownloadManager.defaultConcurrency
    ) {
        self.store = store
        self.downloader = downloader
        self.maxConcurrent = max(1, maxConcurrent)

        var continuation: AsyncStream<Event>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.eventContinuation = continuation
    }

    deinit {
        eventContinuation?.finish()
    }

    // MARK: - Menjalankan

    /// Mengambil pekerjaan yang siap dan menjalankannya, paling banyak
    /// `maxConcurrent` sekaligus. Tidak pernah tidur — pemanggil yang mengatur
    /// iramanya, sehingga uji tidak perlu menunggu backoff sungguhan.
    @discardableResult
    public func processAvailable(now: Date = Date()) async -> Summary {
        var summary = Summary()

        let jobs: [DownloadJob]
        do {
            jobs = try await store.claimNext(limit: maxConcurrent, now: now)
        } catch {
            return summary
        }
        guard !jobs.isEmpty else { return summary }

        // Hasil dikumpulkan dulu, baru dijumlahkan — `summary` milik actor dan
        // tidak boleh disentuh dari dalam task grup.
        let results = await withTaskGroup(of: Outcome.self, returning: [Outcome].self) { group in
            for job in jobs {
                group.addTask { [self] in await run(job, now: now) }
            }
            var collected: [Outcome] = []
            for await result in group { collected.append(result) }
            return collected
        }

        for result in results {
            switch result {
            case .completed:        summary.completed += 1
            case .retrying:         summary.failed += 1
            case .permanentFailure: summary.permanentlyFailed += 1
            }
        }
        return summary
    }

    private enum Outcome: Sendable {
        case completed
        case retrying
        case permanentFailure
    }

    /// Loop untuk aplikasi: memproses, lalu menunggu sebentar, lalu memproses lagi.
    public func run(pollInterval: Duration = .seconds(2)) async {
        guard !isRunning else { return }
        isRunning = true
        _ = try? await store.requeueStaleJobs()

        while isRunning {
            let summary = await processAvailable()
            if !summary.didWork {
                try? await Task.sleep(for: pollInterval)
            }
            if Task.isCancelled { break }
        }
    }

    public func stop() {
        isRunning = false
    }

    // MARK: - Satu pekerjaan

    private func run(_ job: DownloadJob, now: Date) async -> Outcome {
        emit(.started(job))

        do {
            let outcome = try await downloader.download(job: job) { [weak self] done, total in
                guard let self else { return }
                Task { await self.recordProgress(jobID: job.id, done: done, total: total) }
            }

            try await store.updateProgress(
                id: job.id,
                bytesDone: outcome.bytesWritten,
                etag: outcome.etag,
                supportsRange: outcome.supportsRange
            )
            try await store.markCompleted(id: job.id, fileSize: outcome.bytesWritten, now: now)
            emit(.finished(jobID: job.id, trackID: job.trackID))
            return .completed

        } catch {
            return await handleFailure(job: job, error: error, now: now)
        }
    }

    private func handleFailure(job: DownloadJob, error: Error, now: Date) async -> Outcome {
        let downloadError = error as? DownloadError
        let reason = error.localizedDescription

        // Kesalahan permanen tidak akan membaik dengan mencoba ulang, jadi
        // percobaannya langsung dihabiskan alih-alih membuang lima putaran
        // backoff untuk hasil yang sama.
        let isPermanent = downloadError?.isPermanent ?? false
        let attemptsAfter = job.attempts + 1
        let willRetry = !isPermanent && attemptsAfter < job.maxAttempts

        var retryAt: Date?
        if willRetry {
            // `Retry-After` dari server didahulukan daripada backoff kita
            // sendiri — server yang paling tahu kapan ia siap lagi.
            if case .rateLimited(let retryAfter) = downloadError, let retryAfter {
                retryAt = now.addingTimeInterval(retryAfter)
            } else {
                retryAt = now.addingTimeInterval(Backoff.delay(forAttempt: attemptsAfter))
            }
        }

        try? await store.markFailed(id: job.id, error: reason, retryAt: retryAt, now: now)
        if isPermanent {
            try? await store.setStatus(id: job.id, .cancelled)
        }

        emit(.failed(jobID: job.id, reason: reason, willRetry: willRetry))
        return willRetry ? .retrying : .permanentFailure
    }

    private func recordProgress(jobID: Int64, done: Int64, total: Int64?) async {
        try? await store.updateProgress(id: jobID, bytesDone: done, bytesTotal: total)
        emit(.progress(jobID: jobID, bytesDone: done, bytesTotal: total))
    }

    private func emit(_ event: Event) {
        eventContinuation?.yield(event)
    }
}
