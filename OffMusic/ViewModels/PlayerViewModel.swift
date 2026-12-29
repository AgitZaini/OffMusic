import Foundation
import Observation
import LibraryKit
import PlayerKit

/// Jembatan antara `Player` (sebuah actor) dan tampilan SwiftUI.
///
/// Posisi pemutaran ditarik dengan pengatur waktu, bukan didorong dari mesin
/// audio: mesin merender ribuan frame per detik, dan mengalirkan setiap
/// perubahan ke UI akan menggambar ulang jauh lebih sering daripada yang bisa
/// dilihat mata.
@MainActor
@Observable
final class PlayerViewModel {

    private let player: Player

    private(set) var currentTrack: Track?
    private(set) var isPlaying = false
    private(set) var positionSeconds: Double = 0
    private(set) var durationSeconds: Double = 0

    private(set) var isShuffled = false
    private(set) var repeatMode: RepeatMode = .off
    private(set) var upNext: [Track] = []

    /// Pesan saat sebuah track dilewati — misalnya belum diunduh.
    private(set) var notice: String?

    var volume: Double = 1 {
        didSet {
            let value = volume
            Task { await player.setVolume(Float(value)) }
        }
    }

    /// Posisi yang sedang digeser pengguna. Selama menggeser, tampilan mengikuti
    /// nilai ini alih-alih posisi mesin, supaya penanda tidak melompat-lompat.
    var scrubPosition: Double?

    /// `deinit` tidak boleh menyentuh properti yang terisolasi ke main actor,
    /// jadi kedua task disimpan di kotak terpisah yang aman dipanggil dari
    /// konteks mana pun.
    private final class TaskBox: @unchecked Sendable {
        var event: Task<Void, Never>?
        var tick: Task<Void, Never>?
        func cancelAll() {
            event?.cancel()
            tick?.cancel()
        }
    }

    private let tasks = TaskBox()

    var displayPosition: Double { scrubPosition ?? positionSeconds }

    /// ArchiveKit menyertakan halaman sumber di akhir kredit. Tautkan hanya
    /// halaman item tersebut, tanpa menafsirkan nama artis sebagai Markdown.
    static func credit(_ text: String) -> AttributedString {
        var credit = AttributedString(text)
        if let start = text.range(of: "https://archive.org/details/", options: .backwards),
           let url = URL(string: String(text[start.lowerBound...])),
           let range = credit.range(of: String(text[start.lowerBound...]), options: .backwards) {
            credit[range].link = url
        }
        return credit
    }

    var progress: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(1, max(0, displayPosition / durationSeconds))
    }

    init(player: Player) {
        self.player = player
    }

    /// Pratinjau tanpa menyalakan mesin audio atau membuka berkas pengguna.
    static func snapshot(player: Player, track: Track?) -> PlayerViewModel {
        let model = PlayerViewModel(player: player)
        model.currentTrack = track
        model.isPlaying = track != nil
        model.durationSeconds = Double(track?.durationMS ?? 0) / 1000
        model.positionSeconds = model.durationSeconds * 0.36
        return model
    }

    deinit {
        tasks.cancelAll()
    }

    func start() {
        guard tasks.event == nil else { return }

        tasks.event = Task { [weak self] in
            guard let self else { return }
            for await event in self.player.events {
                guard !Task.isCancelled else { return }
                await self.handle(event)
            }
        }

        // Empat kali per detik sudah cukup halus untuk penanda posisi, dan jauh
        // lebih hemat daripada mengikuti laju render audio.
        tasks.tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                await self?.refreshPosition()
            }
        }
    }

    private func handle(_ event: Player.Event) async {
        switch event {
        case .stateChanged(let state):
            currentTrack = state.track
            if case .playing = state { isPlaying = true } else { isPlaying = false }
            await refreshPosition()
            await refreshQueue()

        case .skipped(let track, let reason):
            notice = "“\(track.title)” dilewati: \(reason)"

        case .finishedQueue:
            isPlaying = false
            currentTrack = nil
            positionSeconds = 0
            durationSeconds = 0
        }
    }

    private func refreshPosition() async {
        guard scrubPosition == nil else { return }
        positionSeconds = await player.currentTimeSeconds
        durationSeconds = await player.durationSeconds
    }

    private func refreshQueue() async {
        let queue = await player.currentQueue
        upNext = Array(queue.upcoming.prefix(50))
        isShuffled = queue.isShuffled
        repeatMode = queue.repeatMode
    }

    // MARK: - Aksi

    func shuffle(tracks: [Track]) async {
        let offline = tracks.filter(\.isOffline)
        guard let index = offline.indices.randomElement() else { return }
        await player.setShuffled(true)
        await play(tracks: offline, startingAt: index)
    }

    func play(tracks: [Track], startingAt index: Int) async {
        guard tracks.indices.contains(index) else { return }
        await player.setQueue(tracks, startingAt: index)
        do {
            try await player.play()
        } catch {
            notice = error.localizedDescription
        }
        await refreshQueue()
    }

    func playUpcoming(_ track: Track) async {
        let queue = await player.currentQueue
        guard track.isOffline, let index = queue.items.firstIndex(where: { $0.id == track.id }) else { return }
        do {
            try await player.play(startingAt: index)
        } catch {
            notice = error.localizedDescription
        }
    }

    func playPause() async {
        await player.playPause()
    }

    func next() async {
        try? await player.next()
    }

    func previous() async {
        try? await player.previous()
    }

    func beginScrub(to seconds: Double) {
        scrubPosition = seconds
    }

    func endScrub() async {
        guard let target = scrubPosition else { return }
        scrubPosition = nil
        try? await player.seek(toSeconds: target)
        await refreshPosition()
    }

    func toggleShuffle() async {
        isShuffled.toggle()
        await player.setShuffled(isShuffled)
        await refreshQueue()
    }

    func cycleRepeatMode() async {
        repeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        await player.setRepeatMode(repeatMode)
    }

    func dismissNotice() { notice = nil }
}
