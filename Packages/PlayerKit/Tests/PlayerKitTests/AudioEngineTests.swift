import Foundation
import Testing
import LibraryKit
@testable import PlayerKit

enum AudioFixture {
    static func url(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(
            forResource: name, withExtension: "flac", subdirectory: "Fixtures"
        ) else {
            throw Failure.missing(name)
        }
        return url
    }

    enum Failure: Error, CustomStringConvertible {
        case missing(String)
        var description: String {
            switch self { case .missing(let n): return "fixture \(n).flac tidak ditemukan" }
        }
    }
}

/// Mesin audio diuji dalam mode render offline: tanpa perangkat keras, dan
/// hasilnya deterministik. Yang diperiksa bukan cuma "tidak error", tapi bahwa
/// audionya benar-benar mengalir.
@Suite("Mesin audio", .serialized)
struct AudioEngineTests {

    @Test("memutar berkas menghasilkan audio, bukan kesunyian")
    func producesActualAudio() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))

        let peak = try await engine.renderOffline(frameCount: 22_050)
        #expect(peak > 0.1, "tidak ada audio yang keluar (puncak \(peak))")
        #expect(await engine.isPlaying)
    }

    @Test("durasi terbaca dari berkas")
    func readsDuration() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        // Fixture-nya tepat satu detik pada 44,1 kHz.
        #expect(abs(await engine.durationSeconds - 1.0) < 0.05)
    }

    @Test("posisi maju seiring audio dirender")
    func positionAdvances() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        #expect(await engine.currentTimeSeconds == 0)

        _ = try await engine.renderOffline(frameCount: 22_050)   // setengah detik
        let posisi = await engine.currentTimeSeconds
        #expect(posisi > 0.4 && posisi < 0.6, "posisi \(posisi) tidak masuk akal")
    }

    @Test("jeda menghentikan aliran audio")
    func pauseStopsAudio() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        _ = try await engine.renderOffline(frameCount: 4096)

        await engine.pause()
        #expect(await engine.isPlaying == false)

        let peak = try await engine.renderOffline(frameCount: 8192)
        #expect(peak == 0, "masih ada bunyi setelah dijeda (puncak \(peak))")
    }

    @Test("lanjut setelah jeda mengalirkan audio lagi")
    func resumeRestartsAudio() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        _ = try await engine.renderOffline(frameCount: 4096)
        await engine.pause()
        _ = try await engine.renderOffline(frameCount: 4096)

        await engine.resume()
        #expect(await engine.isPlaying)
        #expect(try await engine.renderOffline(frameCount: 8192) > 0.1)
    }

    @Test("seek memindahkan posisi")
    func seekMovesPosition() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))

        try await engine.seek(toSeconds: 0.5)
        #expect(abs(await engine.currentTimeSeconds - 0.5) < 0.05)
        // Masih ada sisa audio setelah titik seek.
        #expect(try await engine.renderOffline(frameCount: 8192) > 0.1)
    }

    @Test("seek melewati akhir berkas tidak melempar")
    func seekPastEndIsSafe() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        try await engine.seek(toSeconds: 999)
        let posisi = await engine.currentTimeSeconds
        let durasi = await engine.durationSeconds
        #expect(posisi <= durasi + 0.01)
    }

    @Test("berhenti membersihkan keadaan")
    func stopClearsState() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        await engine.stop()

        #expect(await engine.isPlaying == false)
        #expect(await engine.currentTimeSeconds == 0)
        #expect(await engine.durationSeconds == 0)
    }

    @Test("berkas rusak melempar error yang bisa dibaca")
    func rejectsUnreadableFile() async throws {
        let engine = AudioEngine(mode: .offline)
        let bogus = FileManager.default.temporaryDirectory
            .appendingPathComponent("bukan-audio-\(UUID().uuidString).flac")
        try Data("bukan audio".utf8).write(to: bogus)
        defer { try? FileManager.default.removeItem(at: bogus) }

        await #expect(throws: PlayerError.self) {
            try await engine.play(url: bogus)
        }
    }

    // MARK: - Gapless

    /// Inti alasan proyek ini memakai `AVAudioEngine` alih-alih `AVPlayer`.
    @Test("track berikutnya bisa dijadwalkan di depan saat formatnya sama")
    func prescheduleSucceedsForMatchingFormat() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))

        let scheduled = try await engine.scheduleNext(url: try AudioFixture.url("kedua44"))
        #expect(scheduled, "berkas dengan format sama harus bisa dijadwalkan di depan")
    }

    /// Batas yang jujur: mengganti format sambungan wajib memutus node, dan
    /// pemutusan itu sendiri yang menciptakan celah. Jadi gapless hanya berlaku
    /// antar-track dengan format sama — perpindahan 44,1 kHz ke 48 kHz tetap
    /// berjeda, dan pemanggil menanganinya lewat jalur `play` biasa.
    @Test("sample rate berbeda ditolak untuk penjadwalan di depan")
    func prescheduleFailsForDifferentSampleRate() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))

        let scheduled = try await engine.scheduleNext(url: try AudioFixture.url("nada48"))
        #expect(!scheduled, "format berbeda seharusnya tidak diklaim gapless")
    }

    /// Dua berkas berturut-turut harus terdengar bersambung — tidak ada blok
    /// hening di perbatasannya.
    @Test("dua track terjadwal berbunyi bersambung tanpa celah")
    func gaplessTransitionHasNoSilence() async throws {
        let engine = AudioEngine(mode: .offline)
        try await engine.play(url: try AudioFixture.url("nada44"))
        #expect(try await engine.scheduleNext(url: try AudioFixture.url("kedua44")))

        // Render melewati batas track: satu detik pertama plus sedikit lagi.
        _ = try await engine.renderOffline(frameCount: 43_000)

        // Tepat di perbatasan — kalau ada celah, di sinilah munculnya.
        let diPerbatasan = try await engine.renderOffline(frameCount: 2_205)
        #expect(diPerbatasan > 0.1, "ada kesunyian di batas track (puncak \(diPerbatasan))")

        // Dan berkas kedua terus berbunyi setelahnya.
        let setelahnya = try await engine.renderOffline(frameCount: 22_050)
        #expect(setelahnya > 0.1, "berkas kedua tidak ikut berbunyi (puncak \(setelahnya))")
    }
}

@Suite("Kejadian mesin audio", .serialized)
struct AudioEngineEventTests {

    actor Counter {
        private(set) var count = 0
        func increment() { count += 1 }
    }

    /// Callback penjadwalan adalah satu-satunya cara `Player` tahu bahwa sebuah
    /// berkas habis. Kalau ini diam, antrian tidak akan pernah maju sendiri.
    @Test("berkas yang habis memancarkan kejadian fileFinished")
    func emitsFileFinished() async throws {
        let engine = AudioEngine(mode: .offline)
        let counter = Counter()
        let stream = engine.events
        let task = Task { for await _ in stream { await counter.increment() } }
        defer { task.cancel() }

        try await engine.play(url: try AudioFixture.url("nada44"))
        _ = try await engine.renderOffline(frameCount: 50_000)

        #expect(await waitUntil { await counter.count >= 1 },
                "callback penjadwalan tidak menyala")
    }
}
