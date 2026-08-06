import Foundation
import Testing
import LibraryKit
import ArchiveKit
@testable import DownloadKit

/// Alur lengkap terhadap archive.org sungguhan: cari → ambil daftar track →
/// masukkan antrian → unduh → track jadi bisa diputar.
///
/// **Mati secara default.** Nyalakan dengan:
///
///     OFFMUSIC_UJI_JARINGAN=1 swift test
///
/// Uji berstub membuktikan tiap potongan bekerja sendiri-sendiri; hanya uji ini
/// yang membuktikan potongan-potongan itu tersambung — dan bahwa asumsi kita
/// tentang bentuk respons Internet Archive masih benar.
@Suite(
    "Alur unduhan sungguhan",
    .tags(.jaringan),
    .enabled(if: ProcessInfo.processInfo.environment["OFFMUSIC_UJI_JARINGAN"] == "1")
)
struct LiveIntegrationTests {

    @Test("mencari, mengunduh, lalu lagunya bisa diputar")
    func endToEnd() async throws {
        let temp = try TempFolder()
        let database = try LibraryDatabase.inMemory()
        let store = DownloadStore(database: database)
        let library = LibraryStore(database: database)
        let manager = DownloadManager(store: store, maxConcurrent: 2)
        let source = InternetArchiveSource()

        // 1. Cari item yang lisensinya jelas.
        let results = try await source.search(
            query: "collection:netlabels AND licenseurl:[* TO *]", page: 1, rows: 10
        )
        #expect(!results.items.isEmpty)

        // 2. Cari satu item yang benar-benar berisi audio, dan ambil track
        //    terkecilnya supaya uji ini tidak menarik ratusan megabyte.
        var chosen: RemoteTrack?
        var chosenItem: RemoteItem?
        for item in results.items.prefix(5) {
            guard let tracks = try? await source.tracks(forItem: item.identifier, quality: .smallest),
                  let smallest = tracks.filter({ ($0.sizeBytes ?? .max) < 12_000_000 })
                      .min(by: { ($0.sizeBytes ?? .max) < ($1.sizeBytes ?? .max) })
            else { continue }
            chosen = smallest
            chosenItem = item
            break
        }

        let track = try #require(chosen, "tidak ada item berisi audio berukuran wajar")
        let item = try #require(chosenItem)

        // 3. Masukkan ke antrian. Barisnya langsung muncul di perpustakaan,
        //    ditandai belum diunduh, dengan lisensi dan atribusinya.
        let jobID = try await store.enqueue(track, into: temp.url)
        let queued = try #require(try await store.job(id: jobID))
        let trackID = try #require(queued.trackID)

        let beforeDownload = try #require(try await library.track(id: trackID))
        #expect(!beforeDownload.isOffline, "seharusnya belum ada berkasnya")
        #expect(beforeDownload.license == track.license.code)

        // Atribusi wajib terisi untuk lisensi yang mensyaratkannya.
        if track.license.requiresAttribution {
            #expect(beforeDownload.attribution?.isEmpty == false)
            #expect(beforeDownload.attribution?.contains(item.identifier) == true)
        }

        // 4. Unduh.
        let summary = await manager.processAvailable()
        let finished = try #require(try await store.job(id: jobID))

        #expect(
            summary.completed == 1,
            "unduhan gagal: \(finished.errorMessage ?? "tanpa pesan")"
        )
        #expect(finished.status == .completed)

        // 5. Berkasnya ada di disk, dan track-nya sekarang bisa diputar.
        #expect(FileManager.default.fileExists(atPath: finished.destinationPath))
        #expect(!FileManager.default.fileExists(atPath: finished.temporaryPath),
                "berkas .partial tertinggal")

        let afterDownload = try #require(try await library.track(id: trackID))
        #expect(afterDownload.isOffline)
        #expect(try afterDownload.playableURL().path == finished.destinationPath)

        // Atribusi tetap utuh setelah unduhan selesai.
        #expect(afterDownload.attribution == beforeDownload.attribution)
    }
}
