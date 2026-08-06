import Foundation
import Testing
import LibraryKit
@testable import PlayerKit

/// Mengumpulkan kejadian dari `Player` selama uji berlangsung.
actor EventCollector {
    private(set) var events: [Player.Event] = []
    private var task: Task<Void, Never>?

    func start(_ player: Player) async {
        let stream = player.events
        task = Task { [weak self] in
            for await event in stream {
                await self?.record(event)
            }
        }
    }

    private func record(_ event: Player.Event) { events.append(event) }
    func stop() { task?.cancel() }

    var skipped: [(Track, String)] {
        events.compactMap {
            if case .skipped(let track, let reason) = $0 { return (track, reason) }
            return nil
        }
    }

    var finishedQueue: Bool {
        events.contains { if case .finishedQueue = $0 { return true }; return false }
    }
}

/// Kejadian sampai lewat `AsyncStream`, jadi ada jeda antara aksi dan
/// terkumpulnya kejadian. Memeriksa langsung setelah aksi akan menghasilkan uji
/// yang kadang lulus kadang tidak — jadi ditunggu sebentar, dengan batas waktu.
func waitUntil(
    timeout: Duration = .milliseconds(2000),
    _ condition: @Sendable () async -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now.advanced(by: timeout)
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

@Suite("Pemutar", .serialized)
struct PlayerTests {

    private func makePlayer() -> Player {
        Player(engine: AudioEngine(mode: .offline))
    }

    private func realTrack(_ id: Int64, fixture: String = "nada44") throws -> Track {
        Track(id: id, title: "Lagu \(id)", filePath: try AudioFixture.url(fixture).path)
    }

    // MARK: - Pemutaran dasar

    @Test("memutar antrian berisi berkas nyata")
    func playsRealQueue() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2)])
        try await player.play()

        let state = await player.state
        #expect(state.track?.id == 1)
        if case .playing = state {} else {
            Issue.record("harusnya sedang memutar, bukan \(state)")
        }
    }

    @Test("jeda dan lanjut bergantian")
    func togglesPlayPause() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1)])
        try await player.play()

        await player.playPause()
        if case .paused = await player.state {} else {
            Issue.record("harusnya terjeda")
        }

        await player.playPause()
        if case .playing = await player.state {} else {
            Issue.record("harusnya kembali memutar")
        }
    }

    @Test("berhenti mengosongkan keadaan")
    func stopResetsState() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1)])
        try await player.play()
        await player.stop()
        #expect(await player.state == .idle)
    }

    @Test("maju ke track berikutnya")
    func movesToNextTrack() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2)])
        try await player.play()
        try await player.next()
        #expect(await player.state.track?.id == 2)
    }

    @Test("maju melewati track terakhir menghentikan pemutaran")
    func advancingPastEndStops() async throws {
        let player = makePlayer()
        let collector = EventCollector()
        await collector.start(player)
        defer { Task { await collector.stop() } }

        await player.setQueue([try realTrack(1)])
        try await player.play()
        try await player.next()

        #expect(await player.state == .idle)
        #expect(await waitUntil { await collector.finishedQueue })
    }

    @Test("mundur pindah ke track sebelumnya kalau baru mulai")
    func previousGoesBackNearStart() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2)], startingAt: 1)
        try await player.play()

        try await player.previous()
        #expect(await player.state.track?.id == 1)
    }

    /// Kebiasaan yang sudah baku di hampir semua pemutar musik: kalau lagu sudah
    /// berjalan cukup jauh, tombol mundur mengulang dari awal.
    @Test("mundur mengulang dari awal kalau lagu sudah berjalan")
    func previousRestartsWhenPastThreshold() async throws {
        // Mesinnya dipegang langsung supaya uji bisa memajukan posisi. Tanpa
        // audio yang benar-benar dirender, posisinya nol dan cabang "ulangi
        // dari awal" tidak akan pernah tersentuh.
        let engine = AudioEngine(mode: .offline)
        let player = Player(engine: engine)
        await player.setQueue([try realTrack(1), try realTrack(2)], startingAt: 1)
        try await player.play()

        _ = try await engine.renderOffline(frameCount: 22_050)   // setengah detik
        #expect(await engine.currentTimeSeconds > 0.1, "posisi tidak maju, uji jadi tidak berarti")

        try await player.previous(restartThresholdSeconds: 0.1)

        #expect(await player.state.track?.id == 2, "harusnya tetap di track yang sama")
        #expect(await engine.currentTimeSeconds < 0.1, "harusnya kembali ke awal lagu")
    }

    // MARK: - Gangguan sesi audio
    //
    // Handler-handlernya sendiri tidak menyentuh AVAudioSession — hanya
    // AudioSessionCoordinator yang melakukannya, dan itu dipagari #if
    // os(iOS). Jadi state machine-nya bisa diuji langsung di macOS lewat
    // handleInterruptionBegan/Ended, tanpa perlu simulator.

    @Test("gangguan menjeda track yang sedang berputar")
    func interruptionPausesPlayback() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1)])
        try await player.play()

        await player.handleInterruptionBegan()

        if case .paused = await player.state {} else {
            Issue.record("harusnya terjeda oleh gangguan")
        }
        #expect(await player.pausedByInterruptionForTesting)
    }

    @Test("gangguan berakhir dengan shouldResume melanjutkan pemutaran")
    func interruptionEndedResumesWhenAllowed() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1)])
        try await player.play()
        await player.handleInterruptionBegan()

        await player.handleInterruptionEnded(shouldResume: true)

        if case .playing = await player.state {} else {
            Issue.record("harusnya lanjut memutar")
        }
        #expect(await player.pausedByInterruptionForTesting == false)
    }

    @Test("gangguan berakhir tanpa shouldResume tetap terjeda")
    func interruptionEndedRespectsNoResume() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1)])
        try await player.play()
        await player.handleInterruptionBegan()

        await player.handleInterruptionEnded(shouldResume: false)

        if case .paused = await player.state {} else {
            Issue.record("harusnya tetap terjeda — sistem tidak mengizinkan lanjut otomatis")
        }
    }

    /// Regresi. Skenario: gangguan menjeda track A secara otomatis, lalu
    /// sebelum notifikasi "gangguan berakhir" tiba, pengguna memutar track B
    /// dan menjeda B secara manual lewat `pause()` (bukan `playPause()`).
    /// Kalau `pause()` tidak ikut membersihkan `pausedByInterruption`, flag
    /// basi dari gangguan track A membuat notifikasi yang tertunda itu
    /// melanjutkan track B secara otomatis — padahal pengguna sendiri yang
    /// menjedanya.
    @Test("jeda manual setelah gangguan lama tidak ikut dilanjutkan otomatis")
    func manualPauseAfterStaleInterruptionIsNotAutoResumed() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2, fixture: "kedua44")])

        try await player.play(startingAt: 0)
        await player.handleInterruptionBegan()
        #expect(await player.pausedByInterruptionForTesting)

        // Pengguna memutar track lain, lalu menjedanya secara manual.
        try await player.play(startingAt: 1)
        await player.pause()
        #expect(await player.state.track?.id == 2)

        // Flag basi tidak boleh tersisa setelah jeda manual.
        #expect(
            await player.pausedByInterruptionForTesting == false,
            "pause() tidak membersihkan flag gangguan lama"
        )

        // Notifikasi gangguan yang tertunda akhirnya tiba.
        await player.handleInterruptionEnded(shouldResume: true)

        // Track B harus tetap terjeda — pengguna yang menjedanya, bukan sistem.
        if case .paused(let track) = await player.state {
            #expect(track.id == 2)
        } else {
            Issue.record("track yang dijeda manual tidak boleh lanjut otomatis")
        }
    }

    // MARK: - Track yang tidak bisa diputar

    /// Aturan paling penting di seluruh proyek: `file_path` boleh NULL, dan
    /// track seperti itu tidak boleh diam-diam menghasilkan kesunyian.
    @Test("track yang belum diunduh dilewati dan dilaporkan")
    func skipsUndownloadedTrack() async throws {
        let player = makePlayer()
        let collector = EventCollector()
        await collector.start(player)
        defer { Task { await collector.stop() } }

        let belumDiunduh = Track(
            id: 1, title: "Belum diunduh", filePath: nil,
            source: "archive_org", license: "CC-BY-4.0"
        )
        await player.setQueue([belumDiunduh, try realTrack(2)])
        try await player.play()

        // Pemutaran lanjut ke track berikutnya yang memang ada berkasnya.
        #expect(await player.state.track?.id == 2)

        #expect(await waitUntil { await collector.skipped.count == 1 })
        let skipped = await collector.skipped
        #expect(skipped.first?.0.id == 1)
        #expect(skipped.first?.1.contains("belum diunduh") == true,
                "alasannya harus bisa dibaca pengguna, dapat: \(skipped.first?.1 ?? "-")")
    }

    @Test("track yang berkasnya hilang dari disk juga dilewati")
    func skipsTrackWithMissingFile() async throws {
        let player = makePlayer()
        let collector = EventCollector()
        await collector.start(player)
        defer { Task { await collector.stop() } }

        let hilang = Track(id: 1, title: "Hilang", filePath: "/tidak/ada/lagu.flac")
        await player.setQueue([hilang, try realTrack(2)])
        try await player.play()

        #expect(await player.state.track?.id == 2)
        #expect(await waitUntil { await collector.skipped.count == 1 })
    }

    @Test("antrian yang seluruhnya tidak bisa diputar berakhir bersih")
    func allUnplayableEndsCleanly() async throws {
        let player = makePlayer()
        let collector = EventCollector()
        await collector.start(player)
        defer { Task { await collector.stop() } }

        await player.setQueue([
            Track(id: 1, title: "A", filePath: nil),
            Track(id: 2, title: "B", filePath: "/tidak/ada.flac")
        ])
        try await player.play()

        #expect(await player.state == .idle)
        #expect(await waitUntil { await collector.skipped.count == 2 })
        #expect(await waitUntil { await collector.finishedQueue })
    }

    @Test("memutar antrian kosong melempar queueEmpty")
    func emptyQueueThrows() async {
        let player = makePlayer()
        await #expect(throws: PlayerError.queueEmpty) {
            try await player.play()
        }
    }

    // MARK: - Gapless lewat Player

    /// `Player` menjadwalkan track berikutnya begitu yang sekarang mulai —
    /// tanpa itu, `AVAudioPlayerNode` kehabisan buffer di batas track dan
    /// celahnya kembali muncul.
    @Test("track berikutnya dijadwalkan di depan segera setelah pemutaran mulai")
    func preschedulesNextTrack() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2, fixture: "kedua44")])
        try await player.play()

        #expect(await player.hasPrescheduledNextForTesting,
                "track berikutnya tidak dijadwalkan — gapless tidak akan bekerja")
    }

    @Test("track berikutnya yang belum diunduh tidak dijadwalkan di depan")
    func doesNotPrescheduleUnplayableTrack() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), Track(id: 2, title: "Belum", filePath: nil)])
        try await player.play()

        #expect(await player.hasPrescheduledNextForTesting == false)
    }

    @Test("sample rate berbeda tidak diklaim gapless")
    func doesNotClaimGaplessAcrossSampleRates() async throws {
        let player = makePlayer()
        await player.setQueue([try realTrack(1), try realTrack(2, fixture: "nada48")])
        try await player.play()

        #expect(await player.hasPrescheduledNextForTesting == false)
    }

    /// Uji ujung-ke-ujung untuk gapless, dan satu-satunya yang menjalankan
    /// jalur maju-otomatis: `Player.start()` menyimak kejadian mesin, dan saat
    /// berkas pertama habis, berkas kedua **sudah** berbunyi — penunjuk antrian
    /// tinggal digeser tanpa menyentuh mesin audio lagi.
    @Test("antrian maju sendiri di batas track tanpa jeda")
    func advancesAutomaticallyAtTrackBoundary() async throws {
        let engine = AudioEngine(mode: .offline)
        let player = Player(engine: engine)
        await player.start()

        await player.setQueue([try realTrack(1), try realTrack(2, fixture: "kedua44")])
        try await player.play()
        #expect(await player.hasPrescheduledNextForTesting)

        // Fixture-nya masing-masing satu detik pada 44,1 kHz. Render melewati
        // batasnya.
        let peak = try await engine.renderOffline(frameCount: 50_000)
        #expect(peak > 0.1, "audio berhenti di suatu tempat sebelum batas track")

        #expect(
            await waitUntil { await player.state.track?.id == 2 },
            "antrian tidak maju sendiri saat berkas pertama habis"
        )

        // Berkas kedua terus berbunyi setelah perpindahan.
        #expect(try await engine.renderOffline(frameCount: 22_050) > 0.1)
    }

    @Test("antrian berhenti sendiri setelah track terakhir habis")
    func stopsAutomaticallyAfterLastTrack() async throws {
        let engine = AudioEngine(mode: .offline)
        let player = Player(engine: engine)
        let collector = EventCollector()
        await collector.start(player)
        await player.start()
        defer { Task { await collector.stop() } }

        await player.setQueue([try realTrack(1)])
        try await player.play()

        _ = try await engine.renderOffline(frameCount: 50_000)

        #expect(await waitUntil { await collector.finishedQueue })
        #expect(await player.state == .idle)
    }

    // MARK: - Antrian

    @Test("acak dan mode ulangi diteruskan ke antrian")
    func forwardsQueueSettings() async throws {
        let player = makePlayer()
        await player.setQueue(makeTracks(10), startingAt: 0)
        await player.setShuffled(true)
        await player.setRepeatMode(.all)

        let queue = await player.currentQueue
        #expect(queue.isShuffled)
        #expect(queue.repeatMode == .all)
    }
}
