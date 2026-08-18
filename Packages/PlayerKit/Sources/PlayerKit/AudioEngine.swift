import Foundation
import AVFoundation

/// Pembungkus `AVAudioEngine` + `AVAudioPlayerNode`.
///
/// Berbentuk `actor` supaya seluruh operasi engine terserialkan pada satu
/// eksekutor — `AVAudioEngine` tidak aman dipanggil dari beberapa thread
/// sekaligus. Callback penjadwalan datang dari thread audio dan selalu melompat
/// balik ke dalam actor sebelum menyentuh keadaan apa pun.
///
/// **Kenapa `AVAudioPlayerNode`, bukan `AVPlayer`:** gapless. `AVPlayer`
/// menyisipkan jeda antar-track yang merusak album live dan DJ mix.
/// `AVAudioPlayerNode` menerima beberapa berkas terjadwal berturut-turut dan
/// memainkannya bersambung tanpa celah.
public actor AudioEngine {

    /// `.offline` memungkinkan uji merender audio tanpa perangkat keras sama
    /// sekali, dan hasilnya deterministik.
    public enum RenderingMode: Sendable {
        case realtime
        case offline
    }

    public enum Event: Sendable {
        /// Satu berkas terjadwal selesai dimainkan. Pada pemutaran gapless ini
        /// berarti berkas berikutnya sudah mulai berbunyi.
        case fileFinished
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()

    private let mode: RenderingMode
    private let session: AudioSessionCoordinator?
    private var isConfigured = false

    /// Format yang sedang dipakai menyambungkan player ke mixer.
    private var connectedFormat: AVAudioFormat?

    private var currentFile: AVAudioFile?
    private var scheduledAheadFile: AVAudioFile?

    /// Frame yang sudah dilewati karena seek — posisi = frame yang dimainkan
    /// node sejak penjadwalan terakhir, ditambah nilai ini.
    private var seekOffsetFrames: AVAudioFramePosition = 0
    /// Waktu sampel node saat berkas yang sekarang mulai dijadwalkan.
    private var segmentBaseSampleTime: AVAudioFramePosition = 0

    public private(set) var isPlaying = false

    private var eventContinuation: AsyncStream<Event>.Continuation?
    public nonisolated let events: AsyncStream<Event>

    public init(
        mode: RenderingMode = .realtime,
        session: AudioSessionCoordinator? = nil
    ) {
        self.mode = mode
        self.session = session
        var continuation: AsyncStream<Event>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.eventContinuation = continuation
    }

    deinit {
        eventContinuation?.finish()
    }

    // MARK: - Menyiapkan

    private func configureIfNeeded(for format: AVAudioFormat) throws {
        if !isConfigured {
            engine.attach(player)
            isConfigured = true
        }

        // Menyambung ulang hanya kalau formatnya benar-benar berbeda:
        // `AVAudioPlayerNode` menolak berkas yang formatnya tidak cocok dengan
        // sambungannya, dan menyambung ulang selalu memutus bunyi.
        if connectedFormat == nil || !(connectedFormat!.isEqual(format)) {
            if connectedFormat != nil {
                engine.disconnectNodeOutput(player)
            }
            engine.connect(player, to: engine.mainMixerNode, format: format)
            connectedFormat = format
        }

        guard !engine.isRunning else { return }

        if mode == .realtime {
            do {
                try session?.activateForPlayback()
            } catch {
                throw PlayerError.engineFailed(reason: error.localizedDescription)
            }
        }

        if mode == .offline {
            let renderFormat = engine.mainMixerNode.outputFormat(forBus: 0)
            try engine.enableManualRenderingMode(
                .offline, format: renderFormat, maximumFrameCount: 4096
            )
        }
        try engine.start()
    }

    // MARK: - Memutar

    /// Nomor generasi pemutaran saat ini. Dinaikkan setiap kali `play(url:)`,
    /// `stop()`, atau `seek(toSeconds:)` membatalkan apa pun yang sedang
    /// terjadwal di node — `AVAudioPlayerNode.stop()` memanggil completion
    /// handler segmen yang dibatalkan itu juga, bukan cuma yang benar-benar
    /// selesai diputar. Tanpa penanda generasi, callback basi dari segmen yang
    /// baru dibatalkan disalahartikan sebagai "berkas ini selesai", membuat
    /// antrian maju sendiri padahal tidak ada yang benar-benar tuntas diputar.
    private var generation = 0

    /// Memuat dan memutar satu berkas, menggantikan apa pun yang sedang berjalan.
    public func play(url: URL, startingAtSeconds seconds: Double = 0) throws {
        let file = try openFile(at: url)
        try configureIfNeeded(for: file.processingFormat)

        generation += 1
        player.stop()
        scheduledAheadFile = nil
        currentFile = file

        let startFrame = Self.frame(forSeconds: seconds, in: file)
        seekOffsetFrames = startFrame
        segmentBaseSampleTime = currentNodeSampleTime()

        try schedule(file, fromFrame: startFrame, generation: generation)
        player.play()
        isPlaying = true
    }

    /// Menjadwalkan berkas berikutnya **sebelum** yang sekarang selesai.
    /// Inilah mekanisme gapless-nya.
    ///
    /// Mengembalikan `false` kalau formatnya berbeda dari yang sedang tersambung.
    /// Dalam kasus itu gapless memang tidak mungkin: mengganti format sambungan
    /// wajib memutus node, dan pemutusan itu sendiri yang menciptakan celah.
    /// Pemanggil menanganinya di batas track lewat `play(url:)` biasa.
    @discardableResult
    public func scheduleNext(url: URL) throws -> Bool {
        let file = try openFile(at: url)
        guard let connectedFormat, connectedFormat.isEqual(file.processingFormat) else {
            return false
        }

        scheduledAheadFile = file
        // Generasi TIDAK dinaikkan di sini — segmen ini bagian dari sesi
        // pemutaran yang sama dengan yang sekarang berjalan, jadi callback-nya
        // tetap sah sampai `play(url:)`/`stop()`/`seek(toSeconds:)` berikutnya.
        try schedule(file, fromFrame: 0, generation: generation)
        return true
    }

    private func schedule(
        _ file: AVAudioFile, fromFrame startFrame: AVAudioFramePosition, generation scheduledGeneration: Int
    ) throws {
        let remaining = file.length - startFrame
        guard remaining > 0 else {
            finishedPlayingFile(generation: scheduledGeneration)
            return
        }

        // `.dataRendered`, bukan `.dataPlayedBack`, karena dua alasan:
        //
        //   1. `.dataPlayedBack` **tidak pernah menyala** di mode render manual
        //      — "played back" merujuk pemutaran oleh perangkat audio sungguhan,
        //      dan di mode offline tidak ada perangkat. Memakainya berarti
        //      seluruh jalur maju-otomatis tidak bisa diuji sama sekali.
        //
        //   2. Untuk keperluan kita, menyala lebih awal justru benar. Callback
        //      ini dipakai menggeser penunjuk antrian dan menjadwalkan track
        //      berikutnya lagi; audio perpindahannya sendiri sudah diurus node
        //      karena berkasnya memang sudah terjadwal.
        //
        // Konsekuensinya di mode realtime: `state` berpindah ke track berikutnya
        // lebih cepat beberapa milidetik dari yang terdengar, sebesar latensi
        // buffer keluaran. Tidak terasa di UI, dan tidak menciptakan celah.
        player.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(remaining),
            at: nil,
            completionCallbackType: .dataRendered
        ) { [weak self] _ in
            // Callback datang dari thread audio — jangan sentuh keadaan actor
            // di sini, lompat dulu ke dalamnya.
            Task { [weak self] in await self?.finishedPlayingFile(generation: scheduledGeneration) }
        }
    }

    private func finishedPlayingFile(generation callbackGeneration: Int) {
        // Callback basi dari segmen yang sudah dibatalkan oleh play()/stop()/
        // seek() yang lebih baru — abaikan, bukan kejadian nyata.
        guard callbackGeneration == generation else { return }

        // Berkas berikutnya, kalau ada, sudah mulai berbunyi tepat saat ini.
        if let ahead = scheduledAheadFile {
            currentFile = ahead
            scheduledAheadFile = nil
            seekOffsetFrames = 0
            segmentBaseSampleTime = currentNodeSampleTime()
        }
        eventContinuation?.yield(.fileFinished)
    }

    // MARK: - Kendali

    public func pause() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
    }

    public func resume() {
        guard !isPlaying, currentFile != nil else { return }
        if !engine.isRunning { try? engine.start() }
        player.play()
        isPlaying = true
    }

    public func stop() {
        generation += 1
        player.stop()
        engine.stop()
        currentFile = nil
        scheduledAheadFile = nil
        seekOffsetFrames = 0
        segmentBaseSampleTime = 0
        isPlaying = false
    }

    /// Melompat ke detik tertentu di dalam berkas yang sedang diputar.
    ///
    /// Penjadwalan yang sudah dipasang di depan ikut dibuang: setelah seek,
    /// track berikutnya harus dijadwalkan ulang oleh pemanggil, kalau tidak
    /// urutannya bisa meleset.
    public func seek(toSeconds seconds: Double) throws {
        guard let file = currentFile else { return }
        let wasPlaying = isPlaying

        generation += 1
        player.stop()
        scheduledAheadFile = nil

        let frame = Self.frame(forSeconds: seconds, in: file)
        seekOffsetFrames = frame
        segmentBaseSampleTime = currentNodeSampleTime()

        try schedule(file, fromFrame: frame, generation: generation)
        if wasPlaying {
            player.play()
            isPlaying = true
        }
    }

    public var volume: Float {
        get { player.volume }
    }

    public func setVolume(_ value: Float) {
        player.volume = max(0, min(1, value))
    }

    // MARK: - Posisi

    /// Posisi di dalam track yang sedang diputar, dalam detik.
    public var currentTimeSeconds: Double {
        guard let file = currentFile else { return 0 }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return 0 }

        let played = currentNodeSampleTime() - segmentBaseSampleTime
        let position = seekOffsetFrames + max(0, played)
        return min(Double(position) / sampleRate, durationSeconds)
    }

    public var durationSeconds: Double {
        guard let file = currentFile else { return 0 }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return 0 }
        return Double(file.length) / sampleRate
    }

    private func currentNodeSampleTime() -> AVAudioFramePosition {
        // `playerTime(forNodeTime:)` **menegaskan** bahwa waktu node valid dan
        // menghentikan proses kalau tidak — bukan mengembalikan nil. Sebelum
        // player pertama kali berjalan, `lastRenderTime` mengembalikan objek
        // yang bukan nil tapi belum valid, jadi penjagaan di bawah wajib ada.
        guard let nodeTime = player.lastRenderTime,
              nodeTime.isSampleTimeValid || nodeTime.isHostTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime) else { return 0 }
        return playerTime.sampleTime
    }

    private static func frame(forSeconds seconds: Double, in file: AVAudioFile) -> AVAudioFramePosition {
        let sampleRate = file.processingFormat.sampleRate
        let frame = AVAudioFramePosition((max(0, seconds) * sampleRate).rounded())
        return min(frame, file.length)
    }

    private func openFile(at url: URL) throws -> AVAudioFile {
        do {
            return try AVAudioFile(forReading: url)
        } catch {
            throw PlayerError.cannotOpenAudioFile(
                path: url.path, reason: error.localizedDescription
            )
        }
    }

    // MARK: - Render offline (untuk uji)

    /// Merender `frameCount` frame dan mengembalikan amplitudo puncaknya.
    ///
    /// Hanya berarti pada mode `.offline`; dipakai uji untuk membuktikan bahwa
    /// audio benar-benar mengalir, bukan sekadar bahwa tidak ada error.
    public func renderOffline(frameCount: AVAudioFrameCount) throws -> Float {
        guard mode == .offline, engine.isRunning else { return 0 }

        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: engine.manualRenderingFormat,
            frameCapacity: engine.manualRenderingMaximumFrameCount
        ) else { return 0 }

        var remaining = frameCount
        var peak: Float = 0

        while remaining > 0 {
            let chunk = min(remaining, buffer.frameCapacity)
            let status = try engine.renderOffline(chunk, to: buffer)
            guard status == .success else { break }

            if let channels = buffer.floatChannelData {
                for index in 0..<Int(buffer.frameLength) {
                    peak = max(peak, abs(channels[0][index]))
                }
            }
            remaining -= min(remaining, buffer.frameLength)
            if buffer.frameLength == 0 { break }
        }
        return peak
    }
}
