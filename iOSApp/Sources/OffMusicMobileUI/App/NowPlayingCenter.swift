import Foundation
import LibraryKit
import MediaPlayer

/// Menjembatani keadaan pemutar ke Layar Terkunci, Pusat Kendali, dan tombol
/// media di headset/AirPods/mobil.
///
/// Inilah yang membedakan "aplikasi yang kebetulan mengeluarkan suara" dari
/// pemutar musik yang terasa menyatu dengan sistem: begitu layar terkunci,
/// judul, artis, dan sampulnya muncul di sana, penggeser posisinya bisa
/// dipakai, dan tombol jeda di kabel headset berfungsi — tanpa perlu membuka
/// aplikasinya lagi. Untuk aplikasi yang dipakai di pesawat dengan HP di saku,
/// ini bukan pemanis.
///
/// **Kenapa di lapisan aplikasi, bukan di `PlayerKit`:** `MPMediaItemArtwork`
/// menerima `UIImage`, sementara `Packages/` dilarang mengimpor UIKit sama
/// sekali (lihat `CLAUDE.md`). Jadi jembatannya tinggal di sini — `PlayerKit`
/// tetap murni dan tetap bisa dipakai macOS apa adanya.
///
/// Keadaan pemutar dibaca lewat `withObservationTracking`, bukan dengan
/// menambah panggilan ke dalam `PlayerViewModel`. Dengan begitu ViewModel-nya
/// tidak perlu tahu apa-apa soal Layar Terkunci, dan fitur ini bisa dicabut
/// dengan menghapus satu berkas ini saja.
@MainActor
public final class NowPlayingCenter {

    private let player: PlayerViewModel

    /// Yang terakhir dikirim ke sistem. Dipakai untuk menahan pengiriman
    /// berulang: posisi pemutaran diperbarui empat kali per detik, tapi Layar
    /// Terkunci cukup diberi tahu saat lagunya berganti, dijeda, atau
    /// posisinya melompat — sisanya dihitung sendiri oleh sistem dari
    /// `ElapsedPlaybackTime` + `PlaybackRate`.
    private var lastPushed: (trackID: Int64, isPlaying: Bool, elapsed: Double, duration: Double)?

    /// `MPMediaItemArtwork` menahan closure pemuat gambar, jadi membuatnya
    /// ulang setiap kali posisi berubah berarti membaca ulang berkas sampul
    /// berkali-kali per detik.
    private var cachedArtwork: (trackID: Int64, artwork: MPMediaItemArtwork)?

    public init(player: PlayerViewModel) {
        self.player = player
    }

    public func start() {
        registerCommands()
        observe()
        refresh()
    }

    // MARK: - Mengikuti keadaan pemutar

    private func observe() {
        withObservationTracking {
            _ = player.currentTrack
            _ = player.isPlaying
            _ = player.positionSeconds
            _ = player.durationSeconds
        } onChange: { [weak self] in
            // `onChange` menyala **sebelum** nilainya benar-benar berubah, jadi
            // membacanya di sini masih memberi nilai lama — karena itu
            // dilompatkan dulu ke giliran berikutnya, sekalian memasang ulang
            // pengamatannya (sekali pakai, harus di-arm ulang tiap kali).
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refresh()
                self.observe()
            }
        }
    }

    private func refresh() {
        let center = MPNowPlayingInfoCenter.default()

        guard let track = player.currentTrack else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            lastPushed = nil
            cachedArtwork = nil
            return
        }

        let elapsed = player.displayPosition
        let duration = player.durationSeconds
        let isPlaying = player.isPlaying

        if let last = lastPushed,
           last.trackID == track.id,
           last.isPlaying == isPlaying,
           last.duration == duration,
           abs(last.elapsed - elapsed) < 2 {
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistName ?? "Artis tidak diketahui",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: false,
        ]
        if let album = track.albumTitle {
            info[MPMediaItemPropertyAlbumTitle] = album
        }
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork = artwork(for: track) {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        center.nowPlayingInfo = info
        // Mesin audionya `AVAudioEngine`, bukan `AVPlayer`, jadi sistem tidak
        // bisa menyimpulkan sendiri sedang berputar atau tidak — harus
        // diberitahu, kalau tidak tombol di Pusat Kendali bisa tertinggal di
        // keadaan yang salah.
        center.playbackState = isPlaying ? .playing : .paused

        lastPushed = (track.id, isPlaying, elapsed, duration)
    }

    private func artwork(for track: Track) -> MPMediaItemArtwork? {
        if let cached = cachedArtwork, cached.trackID == track.id {
            return cached.artwork
        }
        guard let image = ArtworkLoader.shared.image(at: track.artworkPath) else {
            cachedArtwork = nil
            return nil
        }
        // `@Sendable` wajib: MediaPlayer memanggil closure ini dari antreannya
        // sendiri. Tanpanya closure mewarisi isolasi main actor dari kelas ini,
        // dan pemeriksaan isolasi Swift 6 menghentikan aplikasi saat dipanggil.
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
        cachedArtwork = (track.id, artwork)
        return artwork
    }

    // MARK: - Tombol dari luar aplikasi

    private func registerCommands() {
        let commands = MPRemoteCommandCenter.shared()

        // Semua handler di bawah `@Sendable`, alasannya sama dengan closure
        // sampul di `artwork(for:)` — lihat juga catatan di `run(_:)`.

        // Perintah lompat-detik sengaja dimatikan. Kalau dibiarkan menyala,
        // Layar Terkunci menampilkan tombol maju/mundur 15 detik menggantikan
        // tombol lagu berikutnya/sebelumnya — bukan itu yang diharapkan dari
        // pemutar musik.
        for command in [commands.skipForwardCommand, commands.skipBackwardCommand,
                        commands.seekForwardCommand, commands.seekBackwardCommand] {
            command.isEnabled = false
        }

        commands.playCommand.isEnabled = true
        commands.playCommand.addTarget { @Sendable [weak self] _ in
            self?.run { player in
                if !player.isPlaying { await player.playPause() }
            }
            return .success
        }

        commands.pauseCommand.isEnabled = true
        commands.pauseCommand.addTarget { @Sendable [weak self] _ in
            self?.run { player in
                if player.isPlaying { await player.playPause() }
            }
            return .success
        }

        // Tombol tengah headset & AirPods memakai perintah ini.
        commands.togglePlayPauseCommand.isEnabled = true
        commands.togglePlayPauseCommand.addTarget { @Sendable [weak self] _ in
            self?.run { await $0.playPause() }
            return .success
        }

        commands.nextTrackCommand.isEnabled = true
        commands.nextTrackCommand.addTarget { @Sendable [weak self] _ in
            self?.run { await $0.next() }
            return .success
        }

        commands.previousTrackCommand.isEnabled = true
        commands.previousTrackCommand.addTarget { @Sendable [weak self] _ in
            self?.run { await $0.previous() }
            return .success
        }

        // Menggeser penanda posisi langsung dari Layar Terkunci.
        commands.changePlaybackPositionCommand.isEnabled = true
        commands.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = event.positionTime
            self?.run { player in
                player.beginScrub(to: target)
                await player.endScrub()
            }
            return .success
        }
    }

    /// Perintah dari sistem tiba di luar isolasi main actor, sementara seluruh
    /// `PlayerViewModel` terisolasi ke sana — jadi kerjanya dilempar balik ke
    /// main actor, dan hasilnya dilaporkan optimis sebagai `.success`.
    /// Menunggu hasil sungguhannya berarti memblokir thread yang memanggil.
    private nonisolated func run(_ body: @escaping @MainActor @Sendable (PlayerViewModel) async -> Void) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await body(self.player)
        }
    }
}
