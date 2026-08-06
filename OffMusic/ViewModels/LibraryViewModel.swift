import Foundation
import Observation
import LibraryKit
import AppKit

/// Keadaan layar perpustakaan: daftar album, isi album terpilih, pencarian, dan
/// kemajuan pemindaian.
@MainActor
@Observable
final class LibraryViewModel {

    private let environment: AppEnvironment

    private(set) var albums: [Album] = []
    private(set) var albumTracks: [Track] = []
    private(set) var searchResults: [Track] = []
    private(set) var folders: [FolderStore.Folder] = []

    var selectedAlbumID: Int64?
    var searchText = "" {
        didSet { scheduleSearch() }
    }

    private(set) var isScanning = false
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
            albums = try await environment.library.albums()
            folders = try await environment.folders.all()
            startWatching()
        } catch {
            errorMessage = error.localizedDescription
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
                guard let self, !self.isScanning else { return }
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

    /// Seluruh lagu di perpustakaan. Dibatasi supaya membuka layar ini tidak
    /// menarik 50.000 baris sekaligus ke memori.
    func allTracks(limit: Int = 5_000) async throws -> [Track] {
        try await environment.library.allTracks(limit: limit)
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

    /// Membuka panel pemilih folder, lalu memindainya.
    func addFolder() async {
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
            albums = try await environment.library.albums()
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
