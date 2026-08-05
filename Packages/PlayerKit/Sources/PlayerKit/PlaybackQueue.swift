import Foundation
import LibraryKit

public enum RepeatMode: String, Sendable, CaseIterable {
    case off, all, one
}

/// Antrian pemutaran — murni logika, tanpa menyentuh audio sama sekali.
///
/// Dipisah dari `AudioEngine` supaya seluruh perilaku antrian (acak, ulangi,
/// maju, mundur, sisip) bisa diuji tanpa perangkat audio. Bagian inilah yang
/// paling banyak kasus batasnya, dan paling mahal kalau salah.
public struct PlaybackQueue: Sendable, Equatable {

    /// Isi antrian dalam urutan aslinya. Urutan ini **tidak** berubah saat acak
    /// dinyalakan — yang berubah hanya urutan mainnya.
    public private(set) var items: [Track]

    /// Urutan main: indeks ke dalam `items`. Saat acak mati, isinya
    /// `0, 1, 2, …`; saat acak menyala, isinya permutasi.
    private var order: [Int]

    /// Posisi saat ini di dalam `order`, bukan di dalam `items`.
    private var position: Int?

    public private(set) var isShuffled: Bool
    public var repeatMode: RepeatMode

    public init(
        items: [Track] = [],
        startingAt startIndex: Int? = nil,
        isShuffled: Bool = false,
        repeatMode: RepeatMode = .off
    ) {
        self.items = items
        self.order = Array(items.indices)
        self.isShuffled = false
        self.repeatMode = repeatMode
        self.position = startIndex.flatMap { items.indices.contains($0) ? $0 : nil }

        if isShuffled { setShuffled(true) }
    }

    // MARK: - Keadaan saat ini

    public var currentTrack: Track? {
        guard let position, order.indices.contains(position) else { return nil }
        return items[order[position]]
    }

    /// Indeks track saat ini di dalam `items`.
    public var currentIndex: Int? {
        guard let position, order.indices.contains(position) else { return nil }
        return order[position]
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// Isi antrian dalam urutan main — inilah yang ditampilkan UI sebagai
    /// "berikutnya".
    public var upcoming: [Track] {
        guard let position else { return order.map { items[$0] } }
        return order.dropFirst(position + 1).map { items[$0] }
    }

    // MARK: - Berpindah track

    /// Track berikutnya **tanpa** memindahkan posisi.
    ///
    /// Inilah yang dipakai gapless: buffer track berikutnya harus dijadwalkan
    /// sebelum yang sekarang selesai, jadi antrian perlu bisa ditanya tanpa
    /// ikut maju.
    public func peekNext() -> Track? {
        guard !items.isEmpty else { return nil }
        guard let position else { return order.first.map { items[$0] } }

        // Ulangi satu: track yang sama dijadwalkan lagi.
        if repeatMode == .one { return currentTrack }

        if position + 1 < order.count { return items[order[position + 1]] }
        if repeatMode == .all { return order.first.map { items[$0] } }
        return nil
    }

    /// Maju satu track. Mengembalikan nil kalau sudah di akhir dan `repeatMode`
    /// bukan `.all`.
    @discardableResult
    public mutating func advance() -> Track? {
        guard !items.isEmpty else { return nil }
        guard let current = position else {
            position = 0
            return currentTrack
        }

        if repeatMode == .one { return currentTrack }

        if current + 1 < order.count {
            position = current + 1
        } else if repeatMode == .all {
            position = 0
        } else {
            return nil
        }
        return currentTrack
    }

    /// Mundur satu track.
    ///
    /// `repeatMode == .one` sengaja **tidak** menahan tombol mundur: pengguna
    /// yang menekan "sebelumnya" jelas ingin pindah track, bukan mengulang yang
    /// sedang berputar.
    @discardableResult
    public mutating func goBack() -> Track? {
        guard !items.isEmpty, let current = position else { return nil }

        if current > 0 {
            position = current - 1
        } else if repeatMode == .all {
            position = order.count - 1
        } else {
            return nil   // tetap di track pertama
        }
        return currentTrack
    }

    /// Lompat ke indeks tertentu di dalam `items`.
    @discardableResult
    public mutating func jump(toItemIndex index: Int) -> Track? {
        guard items.indices.contains(index),
              let orderPosition = order.firstIndex(of: index) else { return nil }
        position = orderPosition
        return currentTrack
    }

    // MARK: - Mengubah isi

    public mutating func replace(items newItems: [Track], startingAt startIndex: Int? = nil) {
        let wasShuffled = isShuffled
        items = newItems
        order = Array(newItems.indices)
        isShuffled = false
        position = startIndex.flatMap { newItems.indices.contains($0) ? $0 : nil }
        if wasShuffled { setShuffled(true) }
    }

    public mutating func append(_ track: Track) {
        items.append(track)
        // Tambahan masuk di akhir urutan main, termasuk saat acak menyala —
        // menyisipkannya acak akan membuat track yang baru ditambahkan
        // kadang-kadang terlewat sama sekali.
        order.append(items.count - 1)
    }

    /// Menyisipkan tepat setelah track yang sedang berputar.
    public mutating func insertNext(_ track: Track) {
        items.append(track)
        let newItemIndex = items.count - 1
        if let position {
            order.insert(newItemIndex, at: position + 1)
        } else {
            order.insert(newItemIndex, at: 0)
        }
    }

    /// Menghapus satu track dari antrian.
    ///
    /// Menghapus track yang sedang berputar akan memindahkan posisi ke track
    /// berikutnya, bukan mengosongkan pemutar.
    public mutating func remove(atItemIndex index: Int) {
        guard items.indices.contains(index) else { return }

        let orderPosition = order.firstIndex(of: index)
        items.remove(at: index)
        order.removeAll { $0 == index }
        // Indeks setelah yang dihapus bergeser satu.
        order = order.map { $0 > index ? $0 - 1 : $0 }

        guard let position, let orderPosition else { return }
        if orderPosition < position {
            self.position = position - 1
        } else if orderPosition == position {
            self.position = order.isEmpty ? nil : min(position, order.count - 1)
        }
        if order.isEmpty { self.position = nil }
    }

    public mutating func removeAll() {
        items = []
        order = []
        position = nil
    }

    // MARK: - Acak

    /// Menyalakan atau mematikan acak.
    ///
    /// Track yang sedang berputar **tetap berputar** dan menjadi awal urutan
    /// baru. Kalau tidak, menekan tombol acak akan menghentikan lagu yang
    /// sedang didengarkan — dan itu bukan yang dimaksud pengguna.
    public mutating func setShuffled(_ shuffled: Bool, using generator: inout some RandomNumberGenerator) {
        guard shuffled != isShuffled else { return }
        let current = currentIndex
        isShuffled = shuffled

        if shuffled {
            var rest = Array(items.indices)
            if let current { rest.removeAll { $0 == current } }
            rest.shuffle(using: &generator)
            order = (current.map { [$0] } ?? []) + rest
            position = current == nil ? nil : 0
        } else {
            order = Array(items.indices)
            position = current
        }
    }

    public mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }
}
