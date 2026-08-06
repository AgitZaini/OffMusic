import Foundation
import Testing
import GRDB
@testable import LibraryKit

/// Pemantauan hanya ada di macOS — FSEvents tidak ada di iOS, dan aplikasi iOS
/// disandbox sehingga tidak bisa memantau folder sembarang milik pengguna.
/// Suite ini karena itu digerbangi, bukan dibuat "lulus" dengan menurunkan
/// harapannya: di iOS `FolderWatcher` memang tidak melakukan apa pun.
@Suite("Pemantau folder", .serialized, .enabled(if: FolderWatcher.isSupported))
struct FolderWatcherTests {

    /// Menunggu sampai syaratnya terpenuhi. FSEvents datang dari kernel dengan
    /// jeda yang tidak dijamin, jadi memeriksanya langsung menghasilkan uji yang
    /// kadang lulus kadang tidak.
    private func waitUntil(
        timeout: Duration = .seconds(15),
        _ condition: @Sendable () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var batches: [[String]] = []

        func record(_ paths: [String]) { lock.withLock { batches.append(paths) } }
        var batchCount: Int { lock.withLock { batches.count } }
        var allPaths: [String] { lock.withLock { batches.flatMap { $0 } } }
    }

    @Test("berkas baru memicu laporan perubahan")
    func reportsNewFile() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let watcher = FolderWatcher()
        let collector = Collector()

        watcher.start(paths: [temp.url.path]) { collector.record($0) }
        defer { watcher.stop() }

        // FSEvents butuh sesaat untuk benar-benar aktif sebelum perubahan
        // pertama; menulis terlalu cepat membuat kejadiannya terlewat.
        try await Task.sleep(for: .milliseconds(500))
        try temp.copyFixture("bertag.flac", to: "baru.flac")

        #expect(await waitUntil { collector.batchCount > 0 }, "perubahan tidak pernah dilaporkan")
        #expect(collector.allPaths.contains { $0.contains("baru.flac") })
    }

    /// Menyalin satu album menghasilkan puluhan kejadian dalam hitungan detik.
    /// Kalau tiap kejadian memicu pemindaian sendiri, hasilnya puluhan
    /// pemindaian yang saling menimpa.
    @Test("banyak perubahan beruntun digabung jadi satu laporan")
    func coalescesRapidChanges() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let watcher = FolderWatcher()
        let collector = Collector()

        watcher.start(paths: [temp.url.path]) { collector.record($0) }
        defer { watcher.stop() }

        try await Task.sleep(for: .milliseconds(500))
        for index in 0..<12 {
            try temp.copyFixture("bertag.flac", to: "lagu\(index).flac")
            try await Task.sleep(for: .milliseconds(60))
        }

        #expect(await waitUntil { collector.batchCount > 0 })
        // Beri waktu agar laporan susulan, kalau ada, ikut terhitung.
        try await Task.sleep(for: .seconds(3))

        #expect(
            collector.batchCount <= 3,
            "12 perubahan menghasilkan \(collector.batchCount) laporan — penggabungannya tidak bekerja"
        )
    }

    @Test("berhenti memantau menghentikan laporan")
    func stopEndsReports() async throws {
        let temp = try LibraryScannerTests.TempFolder()
        let watcher = FolderWatcher()
        let collector = Collector()

        watcher.start(paths: [temp.url.path]) { collector.record($0) }
        try await Task.sleep(for: .milliseconds(500))
        watcher.stop()

        try temp.copyFixture("bertag.flac", to: "sesudah-berhenti.flac")
        try await Task.sleep(for: .seconds(3))

        #expect(collector.batchCount == 0)
    }

    @Test("daftar folder kosong tidak melempar")
    func emptyPathsIsSafe() {
        let watcher = FolderWatcher()
        watcher.start(paths: []) { _ in }
        watcher.stop()
    }
}
