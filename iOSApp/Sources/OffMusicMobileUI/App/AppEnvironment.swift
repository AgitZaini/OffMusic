import Foundation
import LibraryKit
import PlayerKit
import ArchiveKit
import DownloadKit

/// Wadah dependensi. Dibangun sekali saat aplikasi mulai, lalu diteruskan ke
/// seluruh ViewModel.
///
/// View tidak pernah menyentuh ini langsung — hanya ViewModel yang boleh, sesuai
/// aturan "view tetap tipis" di `CLAUDE.md`.
@MainActor
public final class AppEnvironment {

    let database: LibraryDatabase
    let library: LibraryStore
    let folders: FolderStore
    let playlists: PlaylistStore
    let scanner: LibraryScanner
    public let player: Player

    let musicSource: any MusicSource
    let downloads: DownloadStore
    let downloadManager: DownloadManager

    /// Tempat berkas hasil unduhan disimpan.
    ///
    /// Folder ini juga didaftarkan sebagai folder perpustakaan, supaya berkas
    /// yang dipindahkan atau dihapus pengguna di luar aplikasi tetap terpantau
    /// pemindaian seperti musik lokal lainnya.
    let downloadFolder: URL

    /// Kalau database gagal dibuka, aplikasi tetap jalan dengan database di
    /// memori supaya pengguna melihat pesan kesalahan alih-alih layar mati.
    private(set) var startupError: String?

    public init() {
        let database: LibraryDatabase
        var startupError: String?
        do {
            database = try LibraryDatabase.open(at: try LibraryDatabase.defaultURL())
        } catch {
            startupError = error.localizedDescription
            database = (try? LibraryDatabase.inMemory()) ?? {
                fatalError("database di memori pun gagal dibuka: \(error)")
            }()
        }

        self.database = database
        self.startupError = startupError
        self.library = LibraryStore(database: database)
        self.folders = FolderStore(database: database)
        self.playlists = PlaylistStore(database: database)

        let artwork = (try? ArtworkCache.defaultDirectory()).map { ArtworkCache(directory: $0) }
        self.scanner = LibraryScanner(
            store: library,
            folders: FolderStore(database: database),
            artwork: artwork
        )
        self.player = Player()

        // Internet Archive meminta User-Agent yang menyebut aplikasi dan kontak.
        // Ganti kontaknya sebelum dipakai di luar pengembangan lokal.
        self.musicSource = InternetArchiveSource(
            userAgent: "OffMusic/0.1 (pemutar musik offline untuk macOS)"
        )
        self.downloads = DownloadStore(database: database)
        self.downloadManager = DownloadManager(store: DownloadStore(database: database))
        // Lokasinya berbeda per platform — `~/Music` di macOS, folder Documents
        // milik aplikasi di iOS, karena iOS tidak punya padanan ~/Music.
        self.downloadFolder = (try? LibraryDatabase.defaultDownloadFolder())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("OffMusic")

        // Di sini, bukan di `start()`: `LibraryListView` memindai lewat `.task`
        // miliknya sendiri, yang bisa mendahului `start()` — dan pemindaian
        // dengan path wadah lama menganggap semua unduhan hilang.
        try? database.relocateContainer(home: NSHomeDirectory(), downloadFolder: downloadFolder)
    }

    public func start() async {
        await player.start()

        // Folder unduhan didaftarkan sekali supaya isinya ikut terpantau
        // pemindaian.
        try? FileManager.default.createDirectory(
            at: downloadFolder, withIntermediateDirectories: true
        )
        _ = try? await folders.add(path: downloadFolder.path)

        // Pengelola unduhan berjalan sepanjang umur aplikasi; ia sendiri yang
        // mengembalikan pekerjaan yang tertinggal `downloading` ke antrian.
        Task { [downloadManager] in
            await downloadManager.run()
        }
    }
}
