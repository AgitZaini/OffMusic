import Foundation
import LibraryKit

/// Pemutar: menggabungkan antrian dengan mesin audio.
///
/// Semua jalur yang menyentuh berkas melewati `Track.playableURL()`, yang
/// melempar kalau `file_path` masih NULL — track hasil pencarian Internet
/// Archive yang belum diunduh tidak boleh diam-diam menghasilkan kesunyian.
public actor Player {

    public enum State: Sendable, Equatable {
        case idle
        case playing(Track)
        case paused(Track)

        public var track: Track? {
            switch self {
            case .idle: return nil
            case .playing(let track), .paused(let track): return track
            }
        }
    }

    /// Kejadian yang perlu diketahui lapisan di atasnya.
    public enum Event: Sendable {
        case stateChanged(State)
        /// Track dilewati karena berkasnya belum ada atau tidak bisa dibuka.
        /// Dilaporkan, bukan didiamkan — pengguna berhak tahu kenapa lagunya
        /// tidak jadi diputar.
        case skipped(Track, reason: String)
        case finishedQueue
    }

    private let engine: AudioEngine
    private let audioSession: AudioSessionCoordinator?
    private var queue: PlaybackQueue
    public private(set) var state: State = .idle

    /// Apakah track berikutnya sudah dijadwalkan di depan. Kalau sudah, berkas
    /// itu mulai berbunyi sendiri saat yang sekarang habis, dan tugas kita cuma
    /// menggeser penunjuk antrian.
    private var hasPrescheduledNext = false

    /// Dijeda oleh gangguan sesi audio (panggilan, headphone lepas), bukan
    /// oleh pengguna — dipakai memutuskan apakah lanjut otomatis setelah gangguan.
    private var pausedByInterruption = false

    private var eventContinuation: AsyncStream<Event>.Continuation?
    public nonisolated let events: AsyncStream<Event>

    private var engineTask: Task<Void, Never>?
    private var sessionTask: Task<Void, Never>?

    public init(engine: AudioEngine? = nil, queue: PlaybackQueue = PlaybackQueue()) {
        #if os(iOS)
        let session = AudioSessionCoordinator()
        self.audioSession = session
        self.engine = engine ?? AudioEngine(session: session)
        #else
        self.audioSession = nil
        self.engine = engine ?? AudioEngine()
        #endif
        self.queue = queue

        var continuation: AsyncStream<Event>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.eventContinuation = continuation
    }

    deinit {
        engineTask?.cancel()
        sessionTask?.cancel()
        audioSession?.stopObserving()
        eventContinuation?.finish()
    }

    /// Mulai menyimak kejadian dari mesin audio.
    ///
    /// Dipisah dari `init` karena `actor` tidak boleh melepas `self` sebelum
    /// inisialisasinya selesai.
    public func start() {
        guard engineTask == nil else { return }

        #if os(iOS)
        audioSession?.startObserving()
        if let audioSession {
            sessionTask = Task { [weak self] in
                guard let self else { return }
                for await event in audioSession.events {
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .interruptionBegan, .routeChangedDeviceUnavailable:
                        await self.handleInterruptionBegan()
                    case .interruptionEnded(let shouldResume):
                        await self.handleInterruptionEnded(shouldResume: shouldResume)
                    }
                }
            }
        }
        #endif

        engineTask = Task { [weak self] in
            guard let self else { return }
            // `events` adalah `let` bertipe Sendable, jadi tidak butuh await.
            for await event in self.engine.events {
                guard !Task.isCancelled else { return }
                switch event {
                case .fileFinished:
                    await self.handleFileFinished()
                }
            }
        }
    }

    // MARK: - Antrian

    public var currentQueue: PlaybackQueue { queue }
    public var currentTrack: Track? { queue.currentTrack }

    public func setQueue(_ tracks: [Track], startingAt index: Int? = nil) {
        queue.replace(items: tracks, startingAt: index)
    }

    public func append(_ track: Track) { queue.append(track) }
    public func insertNext(_ track: Track) { queue.insertNext(track) }

    public func setShuffled(_ shuffled: Bool) { queue.setShuffled(shuffled) }
    public func setRepeatMode(_ mode: RepeatMode) { queue.repeatMode = mode }

    // MARK: - Kendali pemutaran

    /// Memutar antrian dari track saat ini, atau dari `index` kalau diberikan.
    public func play(startingAt index: Int? = nil) async throws {
        if let index {
            guard queue.jump(toItemIndex: index) != nil else {
                throw PlayerError.queueEmpty
            }
        } else if queue.currentTrack == nil {
            guard queue.advance() != nil else { throw PlayerError.queueEmpty }
        }
        try await startCurrentTrack(fromSeconds: 0)
    }

    public func playPause() async {
        switch state {
        case .playing(let track):
            pausedByInterruption = false
            await engine.pause()
            setState(.paused(track))
        case .paused(let track):
            pausedByInterruption = false
            await engine.resume()
            setState(.playing(track))
        case .idle:
            try? await play()
        }
    }

    public func pause() async {
        guard case .playing(let track) = state else { return }
        // Wajib direset di sini juga, sama seperti di playPause(): kalau tidak,
        // jeda manual lewat method ini meninggalkan flag basi dari gangguan
        // sebelumnya. Notifikasi "gangguan berakhir" yang tertunda bisa datang
        // setelahnya dengan shouldResume=true dan state sudah kembali .paused
        // (misalnya karena track baru), sehingga track yang sengaja dijeda
        // pengguna diputar ulang otomatis tanpa diminta.
        pausedByInterruption = false
        await engine.pause()
        setState(.paused(track))
    }

    public func stop() async {
        await engine.stop()
        hasPrescheduledNext = false
        setState(.idle)
    }

    /// Maju satu track secara manual.
    public func next() async throws {
        guard queue.advance() != nil else {
            await stop()
            emit(.finishedQueue)
            return
        }
        try await startCurrentTrack(fromSeconds: 0)
    }

    /// Mundur satu track.
    ///
    /// Kalau lagu sudah berjalan lebih dari tiga detik, tombol ini mengulang
    /// dari awal alih-alih pindah — perilaku yang sudah jadi kebiasaan di hampir
    /// semua pemutar musik.
    public func previous(restartThresholdSeconds: Double = 3) async throws {
        if await engine.currentTimeSeconds > restartThresholdSeconds {
            try await seek(toSeconds: 0)
            return
        }
        guard queue.goBack() != nil else {
            try await seek(toSeconds: 0)
            return
        }
        try await startCurrentTrack(fromSeconds: 0)
    }

    public func seek(toSeconds seconds: Double) async throws {
        try await engine.seek(toSeconds: seconds)
        // Seek membuang penjadwalan di depan; pasang lagi.
        hasPrescheduledNext = false
        await prescheduleNextIfPossible()
    }

    public func setVolume(_ value: Float) async {
        await engine.setVolume(value)
    }

    public var currentTimeSeconds: Double {
        get async { await engine.currentTimeSeconds }
    }

    public var durationSeconds: Double {
        get async { await engine.durationSeconds }
    }

    // MARK: - Jalur internal

    /// Memutar track yang sedang ditunjuk antrian, melewati yang tidak bisa
    /// diputar sampai ketemu yang bisa.
    private func startCurrentTrack(fromSeconds seconds: Double) async throws {
        while let track = queue.currentTrack {
            do {
                let url = try track.playableURL()
                try await engine.play(url: url, startingAtSeconds: seconds)
                setState(.playing(track))
                hasPrescheduledNext = false
                await prescheduleNextIfPossible()
                return
            } catch {
                // Belum diunduh, atau berkasnya hilang. Laporkan lalu lanjut ke
                // track berikutnya — satu berkas bermasalah tidak boleh
                // menghentikan pemutaran seluruh antrian.
                emit(.skipped(track, reason: error.localizedDescription))
                guard queue.advance() != nil else { break }
            }
        }

        await stop()
        emit(.finishedQueue)
    }

    /// Menjadwalkan track berikutnya sebelum yang sekarang selesai.
    ///
    /// Gagal dengan tenang kalau formatnya berbeda: dalam kasus itu gapless
    /// memang tidak mungkin, dan perpindahannya ditangani di batas track lewat
    /// jalur `play` biasa.
    private func prescheduleNextIfPossible() async {
        guard !hasPrescheduledNext, let next = queue.peekNext() else { return }
        guard let url = try? next.playableURL() else { return }

        hasPrescheduledNext = (try? await engine.scheduleNext(url: url)) ?? false
    }

    /// Bukan `private`: dipanggil dari jalur kejadian `AudioSessionCoordinator`
    /// pada `#if os(iOS)`, dan dipanggil langsung oleh uji di platform mana pun
    /// — logikanya sendiri tidak menyentuh API khusus iOS sama sekali.
    func handleInterruptionBegan() async {
        guard case .playing(let track) = state else { return }
        pausedByInterruption = true
        hasPrescheduledNext = false
        await engine.pause()
        setState(.paused(track))
    }

    func handleInterruptionEnded(shouldResume: Bool) async {
        defer { pausedByInterruption = false }
        guard shouldResume, pausedByInterruption else { return }
        guard case .paused(let track) = state else { return }
        await engine.resume()
        setState(.playing(track))
        await prescheduleNextIfPossible()
    }

    private func handleFileFinished() async {
        if hasPrescheduledNext {
            // Berkas berikutnya sudah berbunyi — geser penunjuk antrian saja,
            // jangan sentuh mesin audio, kalau tidak celahnya justru tercipta
            // di sini.
            hasPrescheduledNext = false
            if let track = queue.advance() {
                setState(.playing(track))
                await prescheduleNextIfPossible()
            }
            return
        }

        // Tidak ada yang dijadwalkan di depan: maju dengan cara biasa.
        guard queue.advance() != nil else {
            await stop()
            emit(.finishedQueue)
            return
        }
        try? await startCurrentTrack(fromSeconds: 0)
    }

    /// Gapless tidak punya gejala yang bisa diamati dari luar sampai batas
    /// track terlewat, jadi ujinya perlu bisa menanyakan apakah penjadwalan di
    /// depan benar-benar terpasang.
    var hasPrescheduledNextForTesting: Bool { hasPrescheduledNext }

    /// Sama alasannya dengan `hasPrescheduledNextForTesting`: state internal
    /// yang tidak punya gejala luar sampai skenario tertentu terpicu.
    var pausedByInterruptionForTesting: Bool { pausedByInterruption }

    private func setState(_ newState: State) {
        state = newState
        emit(.stateChanged(newState))
    }

    private func emit(_ event: Event) {
        eventContinuation?.yield(event)
    }
}
