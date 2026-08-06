import AVFoundation
import Testing
@testable import PlayerKit

#if os(iOS)
@Suite("Sesi audio iOS")
struct AudioSessionCoordinatorTests {

    @Test("kategori playback diaktifkan untuk pemutaran realtime")
    func activatesPlaybackCategory() throws {
        let coordinator = AudioSessionCoordinator()
        try coordinator.activateForPlayback()

        let session = AVAudioSession.sharedInstance()
        #expect(session.category == .playback)
        #expect(session.categoryOptions.contains(.allowBluetoothA2DP))
    }

    @Test("aktivasi aman dipanggil berulang")
    func repeatedActivationIsSafe() throws {
        let coordinator = AudioSessionCoordinator()
        try coordinator.activateForPlayback()
        try coordinator.activateForPlayback()
    }
}
#endif
