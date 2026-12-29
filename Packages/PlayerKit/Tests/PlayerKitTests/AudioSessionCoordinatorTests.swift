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
        // `.playback` sudah mengalir ke Bluetooth A2DP dan AirPlay dengan
        // sendirinya. Meminta opsinya secara eksplisit ditolak iPhone fisik
        // dengan OSStatus -50, sementara simulator menerimanya — jadi di sini
        // yang bisa dijaga hanya bahwa opsinya memang tidak dikirim.
        #expect(session.categoryOptions.isEmpty)
    }

    @Test("aktivasi aman dipanggil berulang")
    func repeatedActivationIsSafe() throws {
        let coordinator = AudioSessionCoordinator()
        try coordinator.activateForPlayback()
        try coordinator.activateForPlayback()
    }
}
#endif
