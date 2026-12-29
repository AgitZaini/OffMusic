import Foundation
import Observation
import LibraryKit
import AppKit
import UniformTypeIdentifiers

/// Keadaan layar perpustakaan: daftar album, isi album terpilih, pencarian, dan
/// kemajuan pemindaian.
@MainActor
@Observable
final class LibraryViewModel {

    private let environment: AppEnvironment

    private(set) var albums: [Album] = []
    private(set) var counts = (total: 0, offline: 0)
    private(set) var revision = 0
    enum AlbumOrder: String, CaseIterable {
        case title = "Judul"
        case artist = "Artis"
        case newest = "Tahun terbaru"
    }
    var order: AlbumOrder = .title {
        didSet { sortAlbums() }
    }
    private(set) var albumTracks: [Track] = []
    private(set) var searchResults: [Track] = []
    private(set) var folders: [FolderStore.Folder] = []

    var selectedAlbumID: Int64?
    var searchText = "" {
        didSet { scheduleSearch() }
    }

    private(set) var isScanning = false
    private(set) var isImporting = false
    private(set) var importSummary: String?
    private(set) var scanStatus: String?
    private(set) var errorMessage: String?

    private var searchTask: Task<Void, Never>?

    /// Pemantau folder. Perubahan di disk memicu pemindaian ulang tanpa
    /// pengguna perlu menekan apa pun.
    private let watcher = FolderWatcher()

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var selectedAlbum: Album? {
        albums.first { $0.id == selectedAlbumID }
    }

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    // MARK: - Memuat

    func load() async {
        do {
            try await reloadCollection()
            folders = try await environment.folders.all()
            startWatching()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadCollection() async throws {
        albums = try await environment.library.albums().filter { $0.trackCount > 0 }
        if order != .title { sortAlbums() }
        counts = try await environment.library.trackCounts()
        revision += 1
        if isSearching { scheduleSearch() }
    }

    private func sortAlbums() {
        albums.sort { lhs, rhs in
            switch order {
            case .artist where lhs.artistName != rhs.artistName:
                return (lhs.artistName ?? "").localizedStandardCompare(rhs.artistName ?? "") == .orderedAscending
            case .newest where lhs.year != rhs.year:
                return (lhs.year ?? 0) > (rhs.year ?? 0)
            default:
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        }
    }

    func playableTracks(in album: Album? = nil) async -> [Track] {
        do {
            if let album {
                return try await environment.library.tracks(inAlbum: album.id).filter(\.isOffline)
            }
            return try await environment.library.offlineTracks()
        } catch {
            errorMessage = error.localizedDescription
            return []
        }
    }

    /// Memantau folder perpustakaan, dan memindai ulang saat isinya berubah.
    ///
    /// Pemindaiannya inkremental, jadi menanggapi satu berkas baru tidak berarti
    /// membaca ulang seluruh perpustakaan.
    private func startWatching() {
        let paths = folders.filter(\.isWatched).map(\.path)
        guard !paths.isEmpty else { return }

        watcher.start(paths: paths) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isScanning, !self.isImporting else { return }
                await self.scan()
            }
        }
    }

    func selectAlbum(_ id: Int64?) async {
        selectedAlbumID = id
        guard let id else {
            albumTracks = []
            return
        }
        do {
            albumTracks = try await environment.library.tracks(inAlbum: id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func allTracks() async throws -> [Track] {
        try await environment.library.allTracks()
    }

    // MARK: - Pencarian

    /// Ditunda sebentar supaya setiap ketikan tidak langsung memicu query FTS.
    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchText

        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let self else { return }
            await self.runSearch(query)
        }
    }

    private func runSearch(_ query: String) async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            searchResults = []
            return
        }
        do {
            searchResults = try await environment.library.search(query)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Folder & pemindaian

    func importAudio() async {
        guard !isImporting, !isScanning else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = MetadataReader.audioExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.prompt = "Impor"
        panel.message = "Pilih berkas audio untuk disalin ke folder musik OffMusic."
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK else { return }

        isImporting = true
        defer { isImporting = false }
        importSummary = nil
        let importer = LocalAudioImporter(
            destination: environment.downloadFolder.appendingPathComponent("Impor", isDirectory: true),
            libraryFolders: folders.map { $0.resolvedURL().url }
        )
        let result = await importer.importFiles(panel.urls)
        if result.added + result.existing > 0 { await scan() }
        importSummary = result.summary
    }

    /// Membuka panel pemilih folder, lalu memindainya.
    func addFolder() async {
        guard !isScanning, !isImporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Tambahkan"
        panel.message = "Pilih folder musik untuk dipindai."

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            // `add(url:)`, bukan `add(path:)`: bookmark-nya dibuat selagi akses
            // dari panel pemilih berkas masih terbuka. Kalau ditunda, izinnya
            // sudah hilang dan yang tersimpan cuma teks path.
            try await environment.folders.add(url: url)
            folders = try await environment.folders.all()
            startWatching()
            await scan()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        scanStatus = "Memindai…"
        defer { isScanning = false }

        do {
            let result = try await environment.scanner.scanAllFolders()
            try await reloadCollection()
            if let id = selectedAlbumID {
                albumTracks = try await environment.library.tracks(inAlbum: id)
            }
            scanStatus = Self.summary(for: result)
        } catch {
            errorMessage = error.localizedDescription
            scanStatus = nil
        }
    }

    private static func summary(for result: LibraryScanner.Result) -> String {
        var parts: [String] = []
        if result.added > 0 { parts.append("\(result.added) baru") }
        if result.updated > 0 { parts.append("\(result.updated) diperbarui") }
        if result.removed > 0 { parts.append("\(result.removed) dihapus") }
        if result.failed > 0 { parts.append("\(result.failed) gagal dibaca") }
        if parts.isEmpty { parts.append("tidak ada perubahan") }
        return "Pemindaian selesai — " + parts.joined(separator: ", ")
    }

    func dismissError() { errorMessage = nil }
    func dismissScanStatus() { scanStatus = nil }
}
