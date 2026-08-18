import Foundation
import Observation
import LibraryKit

/// Keadaan layar perpustakaan: daftar album, isi album terpilih, pencarian, dan
/// kemajuan pemindaian.
///
/// Sama persis dengan versi macOS, kecuali cara menambah folder: SwiftUI di
/// iOS memilih folder lewat modifier deklaratif `.fileImporter`, bukan panel
/// modal yang bisa dipanggil langsung dari ViewModel seperti `NSOpenPanel`.
/// Karena itu alurnya dipecah jadi dua — `startAddingFolder()` memicu
/// tampilnya pemilih, `handlePickedFolder(_:)` menangani hasilnya — bukan satu
/// method `addFolder()` yang menunggu sampai selesai.
@MainActor
@Observable
public final class LibraryViewModel {

    private let environment: AppEnvironment

    private(set) var albums: [Album] = []
    private(set) var albumTracks: [Track] = []
    private(set) var searchResults: [Track] = []
    private(set) var folders: [FolderStore.Folder] = []

    var selectedAlbumID: Int64?
    var searchText = "" {
        didSet { scheduleSearch() }
    }

    var isPickingFolder = false

    private(set) var isScanning = false
    private(set) var scanStatus: String?
    private(set) var errorMessage: String?

    private var searchTask: Task<Void, Never>?

    /// Pemantau folder. Tidak melakukan apa pun di iOS — FSEvents tidak ada di
    /// sana, dan aplikasi disandbox sehingga tidak bisa memantau folder
    /// sembarang. Dipanggil apa adanya karena API-nya sama di kedua platform;
    /// lihat `FolderWatcher.isSupported`.
    private let watcher = FolderWatcher()

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var selectedAlbum: Album? {
        albums.first { $0.id == selectedAlbumID }
    }

    public init(environment: AppEnvironment) {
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

    private func startWatching() {
        guard FolderWatcher.isSupported else { return }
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

    func startAddingFolder() {
        isPickingFolder = true
    }

    /// Dipanggil dari `.fileImporter` setelah pengguna memilih folder.
    ///
    /// Bookmark dibuat di sini, selagi akses security-scoped dari pemilih
    /// berkas masih terbuka — sama seperti versi macOS. `.fileImporter`
    /// sendiri sudah membungkus URL yang dikembalikan dengan izin
    /// security-scoped, jadi `startAccessingSecurityScopedResource()` di sini
    /// yang membukanya sebelum `FolderStore.add(url:)` sempat membaca isinya.
    func handlePickedFolder(_ result: Result<URL, Error>) async {
        guard case .success(let url) = result else {
            if case .failure(let error) = result {
                errorMessage = error.localizedDescription
            }
            return
        }

        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }

        do {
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

    // MARK: - Menghapus

    /// Menghapus track dari perpustakaan **dan** berkas fisiknya dari disk.
    /// Ini penghapusan sungguhan — kalau track ini berasal dari Internet
    /// Archive, satu-satunya jalan mendapatkannya lagi adalah mengunduh ulang
    /// lewat Temukan.
    ///
    /// Berkas dihapus dulu, baru baris database — supaya kalau baris
    /// databasenya sempat terhapus lebih dulu tapi berkasnya gagal terhapus,
    /// pemindaian berikutnya tidak diam-diam menemukan berkas itu lagi dan
    /// memasukkannya balik ke perpustakaan.
    func delete(_ track: Track) async {
        if let path = track.filePath {
            deleteFile(atPath: path)
        }
        do {
            try await environment.library.deleteTrack(id: track.id)
            albumTracks.removeAll { $0.id == track.id }
            searchResults.removeAll { $0.id == track.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Folder yang dipilih pengguna lewat panel berkas punya bookmark
    /// security-scoped — aksesnya wajib dibuka dulu, kalau tidak
    /// `FileManager` gagal diam-diam. Folder milik aplikasi sendiri (folder
    /// unduhan) tidak punya bookmark dan selalu bisa diakses langsung.
    private func deleteFile(atPath path: String) {
        guard let owningFolder = folders.first(where: { path.hasPrefix($0.path) }) else {
            try? FileManager.default.removeItem(atPath: path)
            return
        }
        let (url, _) = owningFolder.resolvedURL()
        SecurityScopedFolder.withAccess(to: url) {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    func dismissError() { errorMessage = nil }
    func dismissScanStatus() { scanStatus = nil }
}
