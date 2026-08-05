import Foundation
import Testing
import LibraryKit
@testable import PlayerKit

func makeTrack(_ id: Int64, path: String? = nil) -> Track {
    Track(id: id, title: "Lagu \(id)", filePath: path ?? "/Music/\(id).flac")
}

func makeTracks(_ count: Int) -> [Track] {
    (1...count).map { makeTrack(Int64($0)) }
}

/// Antrian diuji tanpa menyentuh audio sama sekali — ini bagian dengan kasus
/// batas terbanyak, dan paling mahal kalau salah.
@Suite("Antrian pemutaran")
struct PlaybackQueueTests {

    // MARK: - Maju & mundur

    @Test("maju berurutan lalu berhenti di akhir")
    func advancesThenStops() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 0)
        #expect(queue.currentTrack?.id == 1)
        #expect(queue.advance()?.id == 2)
        #expect(queue.advance()?.id == 3)
        #expect(queue.advance() == nil, "repeat off harus berhenti di akhir")
        #expect(queue.currentTrack?.id == 3, "posisi tidak boleh bergeser saat gagal maju")
    }

    @Test("mundur berhenti di track pertama")
    func goesBackAndStops() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 2)
        #expect(queue.goBack()?.id == 2)
        #expect(queue.goBack()?.id == 1)
        #expect(queue.goBack() == nil)
        #expect(queue.currentTrack?.id == 1)
    }

    @Test("antrian kosong tidak melempar apa pun")
    func emptyQueueIsSafe() {
        var queue = PlaybackQueue()
        #expect(queue.currentTrack == nil)
        #expect(queue.advance() == nil)
        #expect(queue.goBack() == nil)
        #expect(queue.peekNext() == nil)
        #expect(queue.isEmpty)
    }

    // MARK: - Mode ulangi

    @Test("ulangi semua berputar kembali ke awal")
    func repeatAllWrapsAround() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 2, repeatMode: .all)
        #expect(queue.advance()?.id == 1)
        #expect(queue.goBack()?.id == 3, "mundur dari track pertama harus ke track terakhir")
    }

    @Test("ulangi satu menahan track yang sama")
    func repeatOneStaysOnTrack() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 1, repeatMode: .one)
        #expect(queue.advance()?.id == 2)
        #expect(queue.advance()?.id == 2)
    }

    /// Pengguna yang menekan "sebelumnya" jelas ingin pindah track, bukan
    /// mengulang yang sedang berputar.
    @Test("ulangi satu tidak menahan tombol mundur")
    func repeatOneDoesNotBlockGoingBack() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 1, repeatMode: .one)
        #expect(queue.goBack()?.id == 1)
    }

    // MARK: - Mengintip berikutnya (dasar gapless)

    /// Gapless bergantung pada ini: buffer track berikutnya dijadwalkan sebelum
    /// yang sekarang selesai, jadi antrian harus bisa ditanya tanpa ikut maju.
    @Test("peekNext tidak menggeser posisi")
    func peekDoesNotAdvance() {
        let queue = PlaybackQueue(items: makeTracks(3), startingAt: 0)
        #expect(queue.peekNext()?.id == 2)
        #expect(queue.peekNext()?.id == 2)
        #expect(queue.currentTrack?.id == 1)
    }

    @Test("peekNext mengikuti mode ulangi", arguments: [
        (RepeatMode.off, nil as Int64?),
        (RepeatMode.all, Int64(1)),
        (RepeatMode.one, Int64(3))
    ])
    func peekRespectsRepeatMode(mode: RepeatMode, expected: Int64?) {
        let queue = PlaybackQueue(items: makeTracks(3), startingAt: 2, repeatMode: mode)
        #expect(queue.peekNext()?.id == expected)
    }

    // MARK: - Acak

    /// Kalau tidak, menekan tombol acak akan menghentikan lagu yang sedang
    /// didengarkan — dan itu bukan yang dimaksud pengguna.
    @Test("menyalakan acak tidak mengganti lagu yang sedang berputar")
    func shufflingKeepsCurrentTrack() {
        var queue = PlaybackQueue(items: makeTracks(20), startingAt: 7)
        let sebelum = queue.currentTrack?.id

        queue.setShuffled(true)

        #expect(queue.currentTrack?.id == sebelum)
        #expect(queue.isShuffled)
        #expect(queue.count == 20, "tidak ada track yang hilang saat diacak")
    }

    @Test("mematikan acak mengembalikan urutan asli di posisi lagu sekarang")
    func unshufflingRestoresOrder() {
        var queue = PlaybackQueue(items: makeTracks(10), startingAt: 3)
        queue.setShuffled(true)
        let sedangDiputar = queue.currentTrack?.id

        queue.setShuffled(false)

        #expect(queue.currentTrack?.id == sedangDiputar)
        #expect(!queue.isShuffled)
        // Urutan berikutnya kembali menuruti urutan asli.
        #expect(queue.peekNext()?.id == (sedangDiputar ?? 0) + 1)
    }

    @Test("acak memuat seluruh track tepat sekali")
    func shuffleIsAPermutation() {
        var generator = SeededGenerator(seed: 42)
        var queue = PlaybackQueue(items: makeTracks(50), startingAt: 0)
        queue.setShuffled(true, using: &generator)

        var dilihat: [Int64] = [queue.currentTrack!.id]
        while let next = queue.advance() { dilihat.append(next.id) }

        #expect(dilihat.count == 50)
        #expect(Set(dilihat).count == 50, "ada track yang terlewat atau muncul dua kali")
    }

    @Test("acak benar-benar mengubah urutan")
    func shuffleActuallyReorders() {
        var generator = SeededGenerator(seed: 7)
        var queue = PlaybackQueue(items: makeTracks(50), startingAt: 0)
        queue.setShuffled(true, using: &generator)

        var urutan: [Int64] = []
        while let next = queue.advance() { urutan.append(next.id) }
        #expect(urutan != Array(2...50).map(Int64.init), "urutannya sama sekali tidak berubah")
    }

    // MARK: - Mengubah isi

    @Test("menambah di akhir tidak menyela lagu yang sedang berputar")
    func appendGoesToEnd() {
        var queue = PlaybackQueue(items: makeTracks(2), startingAt: 0)
        queue.append(makeTrack(99))
        #expect(queue.peekNext()?.id == 2)
        #expect(queue.count == 3)
    }

    @Test("sisip berikutnya masuk tepat setelah lagu sekarang")
    func insertNextGoesRightAfterCurrent() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 0)
        queue.insertNext(makeTrack(99))
        #expect(queue.peekNext()?.id == 99)
        #expect(queue.advance()?.id == 99)
        #expect(queue.advance()?.id == 2)
    }

    @Test("menghapus track sebelum yang sekarang menjaga lagu tetap berputar")
    func removingEarlierTrackKeepsCurrent() {
        var queue = PlaybackQueue(items: makeTracks(4), startingAt: 2)
        #expect(queue.currentTrack?.id == 3)
        queue.remove(atItemIndex: 0)
        #expect(queue.currentTrack?.id == 3)
    }

    /// Menghapus lagu yang sedang berputar tidak boleh mengosongkan pemutar.
    @Test("menghapus track yang sedang berputar pindah ke berikutnya")
    func removingCurrentMovesToNext() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 1)
        queue.remove(atItemIndex: 1)
        #expect(queue.count == 2)
        #expect(queue.currentTrack?.id == 3)
    }

    @Test("menghapus track terakhir saat ia sedang berputar")
    func removingLastCurrentTrack() {
        var queue = PlaybackQueue(items: makeTracks(2), startingAt: 1)
        queue.remove(atItemIndex: 1)
        #expect(queue.count == 1)
        #expect(queue.currentTrack?.id == 1)
    }

    @Test("mengosongkan antrian mengosongkan juga track sekarang")
    func removingEverythingClearsCurrent() {
        var queue = PlaybackQueue(items: makeTracks(2), startingAt: 0)
        queue.remove(atItemIndex: 0)
        queue.remove(atItemIndex: 0)
        #expect(queue.isEmpty)
        #expect(queue.currentTrack == nil)
    }

    @Test("lompat ke indeks tertentu")
    func jumpsToIndex() {
        var queue = PlaybackQueue(items: makeTracks(5), startingAt: 0)
        #expect(queue.jump(toItemIndex: 3)?.id == 4)
        #expect(queue.jump(toItemIndex: 99) == nil, "indeks di luar jangkauan diabaikan")
        #expect(queue.currentTrack?.id == 4)
    }

    @Test("lompat tetap benar setelah diacak")
    func jumpWorksWhenShuffled() {
        var queue = PlaybackQueue(items: makeTracks(10), startingAt: 0)
        queue.setShuffled(true)
        #expect(queue.jump(toItemIndex: 5)?.id == 6)
        #expect(queue.currentTrack?.id == 6)
    }

    @Test("mengganti isi antrian mereset posisi")
    func replaceResetsPosition() {
        var queue = PlaybackQueue(items: makeTracks(3), startingAt: 2)
        queue.replace(items: makeTracks(5), startingAt: 0)
        #expect(queue.currentTrack?.id == 1)
        #expect(queue.count == 5)
    }

    @Test("daftar berikutnya menampilkan sisa antrian")
    func upcomingListsRemainder() {
        let queue = PlaybackQueue(items: makeTracks(4), startingAt: 1)
        #expect(queue.upcoming.map(\.id) == [3, 4])
    }
}

/// Generator berbenih supaya uji acak tetap dapat diulang.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
