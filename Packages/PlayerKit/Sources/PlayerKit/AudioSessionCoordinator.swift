import Foundation
import AVFoundation

/// Mengatur `AVAudioSession` di iOS supaya pemutaran tetap jalan saat layar
/// terkunci dan tombol headset tetap berguna.
///
/// Di macOS tidak ada persyaratan setara — `AVAudioEngine` jalan tanpa ini.
/// API-nya tetap ada supaya pemanggil tidak perlu `#if os(iOS)`.
public final class AudioSessionCoordinator: @unchecked Sendable {

    public enum Event: Sendable {
        case interruptionBegan
        case interruptionEnded(shouldResume: Bool)
        /// Output audio (misalnya headphone) lepas — pemutaran sebaiknya dijeda.
        case routeChangedDeviceUnavailable
    }

    private let lock = NSLock()
    private var isConfigured = false
    private var observers: [NSObjectProtocol] = []

    private var eventContinuation: AsyncStream<Event>.Continuation?
    public nonisolated let events: AsyncStream<Event>

    public init() {
        var continuation: AsyncStream<Event>.Continuation!
        self.events = AsyncStream { continuation = $0 }
        self.eventContinuation = continuation
    }

    deinit {
        stopObserving()
        eventContinuation?.finish()
    }

    /// Dipanggil sebelum `AVAudioEngine.start()` pada mode realtime.
    ///
    /// Aman dipanggil berulang — konfigurasi hanya dijalankan sekali.
    public func activateForPlayback() throws {
        #if os(iOS)
        try lock.withLock {
            guard !isConfigured else { return }
            let session = AVAudioSession.sharedInstance()
            // Tanpa opsi: `.playback` sudah mengalir ke Bluetooth A2DP dan
            // AirPlay dengan sendirinya. Kedua opsi itu hanya sah untuk
            // `.playAndRecord` — iPhone fisik menolaknya dengan OSStatus -50,
            // sementara simulator diam-diam menerimanya.
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            isConfigured = true
        }
        #endif
    }

    /// Mulai mendengarkan gangguan sesi dan perubahan rute output.
    public func startObserving() {
        #if os(iOS)
        lock.withLock {
            guard observers.isEmpty else { return }

            let center = NotificationCenter.default
            observers.append(
                center.addObserver(
                    forName: AVAudioSession.interruptionNotification,
                    object: AVAudioSession.sharedInstance(),
                    queue: nil
                ) { [weak self] notification in
                    self?.handleInterruption(notification)
                }
            )
            observers.append(
                center.addObserver(
                    forName: AVAudioSession.routeChangeNotification,
                    object: AVAudioSession.sharedInstance(),
                    queue: nil
                ) { [weak self] notification in
                    self?.handleRouteChange(notification)
                }
            )
        }
        #endif
    }

    public func stopObserving() {
        #if os(iOS)
        lock.withLock {
            for token in observers {
                NotificationCenter.default.removeObserver(token)
            }
            observers.removeAll()
        }
        #endif
    }

    #if os(iOS)
    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            emit(.interruptionBegan)
        case .ended:
            let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
            let shouldResume = options.contains(.shouldResume)
            // Sesi bisa dinonaktifkan sistem saat gangguan — aktifkan lagi sebelum
            // mesin audio dilanjutkan.
            try? AVAudioSession.sharedInstance().setActive(true)
            emit(.interruptionEnded(shouldResume: shouldResume))
        @unknown default:
            break
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
              reason == .oldDeviceUnavailable else { return }
        emit(.routeChangedDeviceUnavailable)
    }
    #endif

    private func emit(_ event: Event) {
        eventContinuation?.yield(event)
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
