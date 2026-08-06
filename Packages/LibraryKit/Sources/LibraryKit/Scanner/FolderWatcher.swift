import Foundation

#if os(macOS)
import CoreServices
#endif

/// Memantau folder perpustakaan dan memberi tahu saat isinya berubah.
///
/// **Hanya berfungsi di macOS.** Implementasinya memakai FSEvents, yang tidak
/// ada di iOS — dan bukan sekadar API yang hilang: model berkas iOS memang
/// berbeda. Aplikasi iOS disandbox dan tidak bisa memantau folder sembarang
/// milik pengguna, jadi tidak ada padanan langsung yang masuk akal.
///
/// Di platform selain macOS, tipe ini tetap ada dengan API yang sama tapi tidak
/// melakukan apa pun. `isSupported` yang membedakan — periksa itu sebelum
/// menjanjikan pemantauan otomatis kepada pengguna, jangan asumsikan `start()`
/// berhasil hanya karena ia tidak melempar.
public final class FolderWatcher: @unchecked Sendable {

    /// `true` hanya di macOS.
    public static var isSupported: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// Jeda penggabungan. Cukup lama untuk menampung satu operasi salin-tempel
    /// biasa, cukup singkat supaya perubahan terasa langsung.
    public static let coalescingInterval: TimeInterval = 2.0

    public init() {}

    deinit { stop() }

#if os(macOS)

    // MARK: - macOS: FSEvents
    //
    // Memakai FSEvents, bukan polling: memindai ulang 50.000 berkas setiap
    // beberapa detik untuk berjaga-jaga akan membakar baterai tanpa alasan.
    // FSEvents diam sampai benar-benar ada perubahan.
    //
    // Perubahan **digabung** dalam jendela waktu singkat sebelum dilaporkan.
    // Menyalin satu album menghasilkan puluhan kejadian dalam hitungan detik,
    // dan memicu pemindaian untuk tiap berkas berarti puluhan pemindaian yang
    // saling menimpa.

    private let queue = DispatchQueue(label: "id.offmusic.folderwatcher")
    private let lock = NSLock()

    private var stream: FSEventStreamRef?
    private var pendingWork: DispatchWorkItem?
    private var onChange: (@Sendable ([String]) -> Void)?
    private var changedPaths: Set<String> = []

    /// Mulai memantau. Memanggil ulang akan mengganti pantauan sebelumnya.
    public func start(
        paths: [String],
        onChange: @escaping @Sendable ([String]) -> Void
    ) {
        stop()
        guard !paths.isEmpty else { return }

        lock.withLock { self.onChange = onChange }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()

            let cfPaths = unsafeBitCast(paths, to: NSArray.self)
            let changed = (0..<count).compactMap { cfPaths[$0] as? String }
            watcher.recordChange(paths: changed)
        }

        let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            Self.coalescingInterval,
            // FileEvents: laporkan per berkas, bukan per folder — scanner butuh
            // tahu berkas mananya. NoDefer: kirim kejadian pertama segera.
            FSEventStreamCreateFlags(
                kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
            )
        )

        guard let created else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
        lock.withLock { stream = created }
    }

    public func stop() {
        let existing: FSEventStreamRef? = lock.withLock {
            pendingWork?.cancel()
            pendingWork = nil
            onChange = nil
            defer { stream = nil }
            return stream
        }
        guard let existing else { return }
        FSEventStreamStop(existing)
        FSEventStreamInvalidate(existing)
        FSEventStreamRelease(existing)
    }

    /// Menampung perubahan dan menunda pelaporannya.
    ///
    /// Setiap kejadian baru menggeser jadwalnya lagi ke depan, jadi salinan
    /// besar yang berlangsung setengah menit hanya memicu satu laporan setelah
    /// arus kejadiannya benar-benar berhenti.
    private func recordChange(paths: [String]) {
        let work: DispatchWorkItem = lock.withLock {
            changedPaths.formUnion(paths)
            pendingWork?.cancel()

            let item = DispatchWorkItem { [weak self] in self?.flush() }
            pendingWork = item
            return item
        }
        queue.asyncAfter(deadline: .now() + Self.coalescingInterval, execute: work)
    }

    private func flush() {
        let (handler, paths): ((@Sendable ([String]) -> Void)?, [String]) = lock.withLock {
            let collected = Array(changedPaths)
            changedPaths.removeAll()
            pendingWork = nil
            return (onChange, collected)
        }
        guard let handler, !paths.isEmpty else { return }
        handler(paths)
    }

#else

    // MARK: - Platform lain: tidak melakukan apa pun
    //
    // Sengaja tidak diganti implementasi lain. Di iOS, aplikasi hanya bisa
    // memantau folder miliknya sendiri, dan itu perubahan model — bukan
    // penggantian API. Menyediakan tiruan yang setengah bekerja justru
    // menyembunyikan bahwa pemantauan otomatis tidak tersedia.

    public func start(paths: [String], onChange: @escaping @Sendable ([String]) -> Void) {}

    public func stop() {}

#endif
}
