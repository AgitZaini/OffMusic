import Foundation
import GRDB

/// Memindai folder di disk dan menyelaraskan isinya dengan perpustakaan.
///
/// Pemindaian bersifat **inkremental**: berkas yang `mtime`-nya tidak berubah
/// sejak pemindaian terakhir tidak dibuka sama sekali. Untuk perpustakaan
/// besar, inilah bedanya antara pemindaian ulang beberapa detik dan beberapa
/// menit.
public struct LibraryScanner: Sendable {

    private let store: LibraryStore
    private let folders: FolderStore
    private let reader: MetadataReader
    private let artwork: ArtworkCache?

    /// `FileManager` tidak Sendable, jadi tidak disimpan sebagai properti.
    /// `FileManager.default` sendiri aman dipakai lintas thread.
    private var fileManager: FileManager { .default }

    public init(
        store: LibraryStore,
        folders: FolderStore,
        reader: MetadataReader = MetadataReader(),
        artwork: ArtworkCache? = nil
    ) {
        self.store = store
        self.folders = folders
        self.reader = reader
        self.artwork = artwork
    }

    // MARK: - Hasil & kemajuan

    public struct Result: Sendable, Equatable {
        public var added = 0
        public var updated = 0
        public var skipped = 0
        public var removed = 0
        public var failed = 0
        public var artworkCached = 0

        /// Berkas yang gagal dibaca, beserta alasannya. Berkas rusak itu normal
        /// — dilaporkan, bukan menggagalkan pemindaian.
        public var failures: [String] = []

        public var scanned: Int { added + updated + skipped }
    }

    public struct Progress: Sendable {
        public let currentPath: String
        public let processed: Int
        public let total: Int
    }

    // MARK: - Memindai

    /// Memindai seluruh folder yang terdaftar di `library_folders`.
    @discardableResult
    public func scanAllFolders(
        onProgress: (@Sendable (Progress) -> Void)? = nil
    ) async throws -> Result {
        var total = Result()
        for folder in try await folders.all() {
            // Folder diakses lewat bookmark-nya, bukan lewat path apa adanya:
            // di aplikasi yang disandbox, path tidak membawa izin apa pun dan
            // penelusurannya akan mengembalikan folder kosong tanpa error.
            let (url, isStale) = folder.resolvedURL()

            if isStale, let refreshed = try? SecurityScopedFolder.makeBookmark(for: url) {
                // Bookmark usang masih bisa dipakai sekali; disegarkan supaya
                // tetap berguna di sesi berikutnya.
                try? await folders.updateBookmark(id: folder.id, bookmark: refreshed)
            }

            let result = try await SecurityScopedFolder.withAccess(to: url) {
                try await scan(folder: url, onProgress: onProgress)
            }
            total.added += result.added
            total.updated += result.updated
            total.skipped += result.skipped
            total.removed += result.removed
            total.failed += result.failed
            total.artworkCached += result.artworkCached
            total.failures += result.failures
        }
        return total
    }

    @discardableResult
    public func scan(
        folder rawFolder: URL,
        onProgress: (@Sendable (Progress) -> Void)? = nil
    ) async throws -> Result {
        var result = Result()

        // Dikanonikkan lebih dulu supaya path folder dan path berkas hasil
        // penelusuran berada di ruang nama yang sama — lihat penjelasan di
        // `FolderStore.normalize`.
        let folder = URL(fileURLWithPath: FolderStore.normalize(rawFolder.path), isDirectory: true)

        let files = enumerateAudioFiles(under: folder)
        let knownMTimes = try await store.fileModificationTimes(under: folder.path)
        let presentPaths = Set(files.map(\.path))

        var drafts: [TrackDraft] = []

        for (index, url) in files.enumerated() {
            onProgress?(Progress(currentPath: url.path, processed: index, total: files.count))

            let currentMTime = modificationTime(of: url)

            // Inti pemindaian inkremental: kalau berkas sudah dikenal dan
            // mtime-nya sama persis, tidak ada yang perlu dibaca ulang.
            if let known = knownMTimes[url.path] {
                if let known, let currentMTime, known == currentMTime {
                    result.skipped += 1
                    continue
                }
                result.updated += 1
            } else {
                result.added += 1
            }

            do {
                drafts.append(try await reader.read(fileAt: url))
            } catch {
                result.failed += 1
                // Yang tadi sudah dihitung sebagai added/updated ternyata gagal.
                if knownMTimes[url.path] != nil { result.updated -= 1 } else { result.added -= 1 }
                result.failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if !drafts.isEmpty {
            try await store.upsertTracks(drafts)
        }

        result.removed = try await store.pruneMissingFiles(under: folder.path, keeping: presentPaths)
        result.artworkCached = await cacheArtwork()

        try await folders.markScanned(path: folder.path)

        onProgress?(Progress(currentPath: folder.path, processed: files.count, total: files.count))
        return result
    }

    // MARK: - Menelusuri folder

    func enumerateAudioFiles(under folder: URL) -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            // Berkas titik dan isi bundle (.app, .bundle) tidak pernah relevan.
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var files: [URL] = []
        for case let url as URL in enumerator where MetadataReader.isAudioFile(url) {
            let isRegular = (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile
            guard isRegular ?? true else { continue }

            // Dilewatkan transformasi yang **sama persis** dengan path folder.
            // Menyamakan keduanya secara manual tidak bisa diandalkan: di
            // macOS, `FileManager` menelusuri ke `/private/var/...` sementara
            // `resolvingSymlinksInPath()` justru membuang awalan `/private`
            // dan menghasilkan `/var/...`. Keduanya "benar" menurut Foundation,
            // dan hanya konsisten kalau lewat fungsi yang sama.
            files.append(URL(fileURLWithPath: FolderStore.normalize(url.path)))
        }
        // Urutan enumerator tidak dijamin; diurutkan supaya pemindaian
        // berulang menghasilkan urutan kerja yang sama.
        return files.sorted { $0.path < $1.path }
    }

    private func modificationTime(of url: URL) -> Int64? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let date = attributes[.modificationDate] as? Date else { return nil }
        return Int64(date.timeIntervalSince1970)
    }

    // MARK: - Sampul

    private func cacheArtwork() async -> Int {
        guard let artwork else { return 0 }
        guard let pending = try? await store.albumsNeedingArtwork() else { return 0 }

        var cached = 0
        for (albumID, filePath) in pending {
            guard let result = await artwork.artwork(forFileAt: URL(fileURLWithPath: filePath)) else {
                continue
            }
            if (try? await store.setArtwork(albumID: albumID, path: result.path, hash: result.hash)) != nil {
                cached += 1
            }
        }
        return cached
    }
}
