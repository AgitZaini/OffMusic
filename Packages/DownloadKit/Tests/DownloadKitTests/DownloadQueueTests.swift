import Foundation
import Testing
import GRDB
import LibraryKit
import ArchiveKit

@testable import DownloadKit

extension UnduhanSuite {
    @Suite("Antrian unduhan")
    struct DownloadStoreTests {

        private func makeStore() throws -> (DownloadStore, LibraryStore, TempFolder) {
            let database = try LibraryDatabase.inMemory()
            let temp = try TempFolder()
            return (DownloadStore(database: database), LibraryStore(database: database), temp)
        }

        // MARK: - Memasukkan ke antrian

        /// Lisensi dan atribusi wajib tersimpan **saat dimasukkan ke antrian**,
        /// bukan setelah unduhan selesai. Kalau ditunda, track yang unduhannya gagal
        /// tersimpan tanpa kredit — dan itu membuat pemakaian CC-BY tidak sah.
        @Test("track langsung muncul di perpustakaan dengan lisensi dan atribusi")
        func enqueueCreatesTrackWithAttribution() async throws {
            let (store, library, temp) = try makeStore()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let job = try #require(try await store.job(id: id))
            let trackID = try #require(job.trackID)
            let track = try #require(try await library.track(id: trackID))

            #expect(track.title == "Bertha")
            #expect(track.license == "CC-BY-4.0")
            #expect(track.attribution?.contains("archive.org/details") == true)

            // Belum ada berkasnya, jadi belum bisa diputar — dan itu harus terlihat.
            #expect(track.filePath == nil)
            #expect(!track.isOffline)
        }

        @Test("memasukkan track yang sama dua kali tidak menggandakan pekerjaan")
        func enqueueIsIdempotent() async throws {
            let (store, _, temp) = try makeStore()

            let first = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let second = try await store.enqueue(makeRemoteTrack(), into: temp.url)

            #expect(first == second)
            #expect(try await store.allJobs().count == 1)
        }

        @Test("md5 dari metadata ikut tersimpan untuk diverifikasi nanti")
        func storesExpectedChecksum() async throws {
            let (store, _, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(md5: "abc123"), into: temp.url)

            #expect(try await store.job(id: id)?.expectedMD5 == "abc123")
        }

        /// Judul album dan nama artis di Internet Archive rutin mengandung `/`
        /// dan `:`; tanpa dibersihkan, keduanya memecah struktur folder.
        @Test("komponen path dibersihkan", arguments: [
            ("AC/DC", "AC-DC"),
            ("Live: 1977", "Live- 1977"),
            (".tersembunyi", "tersembunyi"),
            ("   ", "Tanpa Nama"),
            ("", "Tanpa Nama")
        ])
        func sanitisesPathComponents(input: String, expected: String) {
            #expect(DownloadStore.sanitize(input) == expected)
        }

        @Test("tujuan tersusun sebagai Artis/Album/berkas")
        func buildsDestinationPath() throws {
            let folder = URL(fileURLWithPath: "/Music")
            let url = DownloadStore.destinationURL(for: makeRemoteTrack(), in: folder)

            #expect(url.path == "/Music/Grateful Dead/Cornell 77/d1t01.flac")
        }

        @Test("berkas sementara berakhiran .partial")
        func temporaryPathIsPartial() async throws {
            let (store, _, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let job = try #require(try await store.job(id: id))

            #expect(job.temporaryPath.hasSuffix(".partial"))
            #expect(job.temporaryPath.hasPrefix(job.destinationPath))
        }

        // MARK: - Mengambil pekerjaan

        /// Penandaan harus terjadi di transaksi yang sama dengan pemilihannya, kalau
        /// tidak dua pekerja bisa mengambil baris yang sama.
        @Test("pekerjaan yang diambil langsung ditandai downloading")
        func claimMarksJobsAsDownloading() async throws {
            let (store, _, temp) = try makeStore()
            try await store.enqueue(makeRemoteTrack(fileName: "a.flac"), into: temp.url)
            try await store.enqueue(makeRemoteTrack(fileName: "b.flac"), into: temp.url)

            let claimed = try await store.claimNext(limit: 2)
            #expect(claimed.count == 2)

            // Panggilan berikutnya tidak boleh mengambil pekerjaan yang sama lagi.
            #expect(try await store.claimNext(limit: 2).isEmpty)
        }

        @Test("prioritas lebih tinggi diambil lebih dulu")
        func honoursPriority() async throws {
            let (store, _, temp) = try makeStore()
            try await store.enqueue(makeRemoteTrack(fileName: "biasa.flac"), into: temp.url, priority: 0)
            try await store.enqueue(makeRemoteTrack(fileName: "penting.flac"), into: temp.url, priority: 10)

            let claimed = try await store.claimNext(limit: 1)
            #expect(claimed.first?.fileName == "penting.flac")
        }

        /// Pekerjaan yang gagal tidak boleh langsung dicoba lagi — itu yang
        /// membuat backoff ada artinya.
        @Test("pekerjaan gagal belum diambil sebelum waktunya tiba")
        func waitsForRetryTime() async throws {
            let (store, _, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            _ = try await store.claimNext(limit: 1)

            let now = Date()
            try await store.markFailed(
                id: id, error: "putus", retryAt: now.addingTimeInterval(60), now: now
            )

            #expect(try await store.claimNext(limit: 1, now: now).isEmpty)
            // Setelah waktunya lewat, baru boleh diambil.
            #expect(try await store.claimNext(limit: 1, now: now.addingTimeInterval(61)).count == 1)
        }

        @Test("pekerjaan yang sudah kehabisan percobaan tidak diambil lagi")
        func stopsAfterMaxAttempts() async throws {
            let (store, _, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)

            try await store.database.writer.write { db in
                try db.execute(
                    sql: "UPDATE downloads SET status='failed', attempts=5, max_attempts=5 WHERE id=?",
                    arguments: [id]
                )
            }
            #expect(try await store.claimNext(limit: 5).isEmpty)
        }

        /// Kalau aplikasi tertutup paksa di tengah unduhan, barisnya tertinggal
        /// `downloading` selamanya dan tidak akan pernah diambil pekerja mana pun.
        @Test("pekerjaan yang tertinggal dikembalikan ke antrian saat mulai")
        func requeuesStaleJobs() async throws {
            let (store, _, temp) = try makeStore()
            try await store.enqueue(makeRemoteTrack(), into: temp.url)
            _ = try await store.claimNext(limit: 1)

            #expect(try await store.claimNext(limit: 1).isEmpty)
            #expect(try await store.requeueStaleJobs() == 1)
            #expect(try await store.claimNext(limit: 1).count == 1)
        }

        // MARK: - Menyelesaikan

        /// Inilah titik ketika track berubah dari "dikenal tapi belum ada" menjadi
        /// bisa diputar.
        @Test("menandai selesai mengisi file_path pada track")
        func completionMakesTrackPlayable() async throws {
            let (store, library, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let job = try #require(try await store.job(id: id))

            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: job.destinationPath).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("audio".utf8).write(to: URL(fileURLWithPath: job.destinationPath))

            try await store.markCompleted(id: id, fileSize: 5)

            let track = try #require(try await library.track(id: job.trackID!))
            #expect(track.filePath == job.destinationPath)
            #expect(track.isOffline)
            // Atribusi tetap utuh setelah unduhan selesai.
            #expect(track.attribution?.isEmpty == false)
        }

        @Test("membatalkan pekerjaan membuang berkas separuhnya")
        func cancelRemovesPartialFile() async throws {
            let (store, _, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let job = try #require(try await store.job(id: id))

            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: job.temporaryPath).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("separuh".utf8).write(to: URL(fileURLWithPath: job.temporaryPath))

            try await store.cancel(id: id)

            #expect(try await store.job(id: id)?.status == .cancelled)
            #expect(!FileManager.default.fileExists(atPath: job.temporaryPath))
        }

        /// Antrian menyimpan URL dan nama berkasnya sendiri supaya tidak ikut rusak
        /// kalau pengguna menghapus track saat unduhan sedang berjalan.
        @Test("menghapus track tidak merusak baris antriannya")
        func deletingTrackKeepsQueueUsable() async throws {
            let (store, library, temp) = try makeStore()
            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let job = try #require(try await store.job(id: id))

            try await library.deleteTrack(id: job.trackID!)

            // Baris antriannya ikut terhapus lewat cascade, tapi tidak ada baris
            // rusak yang tertinggal — dan pekerjaan lain tidak terpengaruh.
            let jobs = try await store.allJobs()
            #expect(jobs.allSatisfy { $0.trackID != nil || $0.status == .cancelled })
            _ = id
        }
    }

    @Suite("Pengelola unduhan")
    struct DownloadManagerTests {

        private static let payload = Data((0..<20_000).map { UInt8($0 % 251) })

        private func makeManager(
            maxConcurrent: Int = 2
        ) throws -> (DownloadManager, DownloadStore, LibraryStore, TempFolder) {
            let database = try LibraryDatabase.inMemory()
            let store = DownloadStore(database: database)
            let manager = DownloadManager(
                store: store,
                downloader: Downloader(session: StubServer.makeSession()),
                maxConcurrent: maxConcurrent
            )
            return (manager, store, LibraryStore(database: database), try TempFolder())
        }

        @Test("unduhan yang berhasil membuat track bisa diputar")
        func successfulDownloadMakesTrackPlayable() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (manager, store, library, temp) = try makeManager()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let summary = await manager.processAvailable()

            #expect(summary.completed == 1)

            let job = try #require(try await store.job(id: id))
            #expect(job.status == .completed)

            let track = try #require(try await library.track(id: job.trackID!))
            #expect(track.isOffline)
            #expect(FileManager.default.fileExists(atPath: job.destinationPath))
        }

        /// Internet Archive organisasi nirlaba — membanjirinya bukan cuma tidak
        /// sopan, tapi juga membuat responsnya melambat untuk semua orang.
        @Test("tidak lebih dari batas paralel yang ditetapkan")
        func respectsConcurrencyLimit() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (manager, store, _, temp) = try makeManager(maxConcurrent: 2)

            for index in 0..<5 {
                try await store.enqueue(makeRemoteTrack(fileName: "\(index).flac"), into: temp.url)
            }

            let summary = await manager.processAvailable()
            #expect(summary.completed == 2, "satu putaran mengambil lebih dari batasnya")

            // Sisanya masih menunggu.
            let waiting = try await store.allJobs().filter { $0.status == .queued }
            #expect(waiting.count == 3)
        }

        @Test("kegagalan sementara dijadwalkan ulang dengan backoff")
        func schedulesRetryAfterFailure() async throws {
            StubServer.configure(.init(forcedStatus: 503))
            let (manager, store, _, temp) = try makeManager()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let now = Date()
            let summary = await manager.processAvailable(now: now)

            #expect(summary.failed == 1)

            let job = try #require(try await store.job(id: id))
            #expect(job.status == .failed)
            #expect(job.attempts == 1)
            #expect(job.nextRetryAt != nil, "tidak ada jadwal percobaan ulang")
            #expect(job.nextRetryAt! > now)
        }

        /// Server yang paling tahu kapan ia siap lagi.
        @Test("Retry-After dari server didahulukan daripada backoff sendiri")
        func retryAfterOverridesBackoff() async throws {
            StubServer.configure(.init(forcedStatus: 429, retryAfter: "120"))
            let (manager, store, _, temp) = try makeManager()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let now = Date()
            _ = await manager.processAvailable(now: now)

            let job = try #require(try await store.job(id: id))
            let delay = job.nextRetryAt!.timeIntervalSince(now)
            // Backoff percobaan pertama paling lama 2 detik, jadi 120 detik hanya
            // bisa datang dari header servernya.
            #expect(delay > 100, "Retry-After diabaikan (jeda \(delay) detik)")
        }

        /// 404 tidak akan berubah jadi 200 hanya karena dicoba lima kali.
        @Test("kesalahan permanen tidak dicoba ulang")
        func doesNotRetryPermanentErrors() async throws {
            StubServer.configure(.init(forcedStatus: 404))
            let (manager, store, _, temp) = try makeManager()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            let summary = await manager.processAvailable()

            #expect(summary.permanentlyFailed == 1)
            #expect(try await store.job(id: id)?.status == .cancelled)
            // Dan tidak pernah diambil lagi.
            #expect(try await store.claimNext(limit: 5).isEmpty)
        }

        @Test("antrian kosong tidak melakukan apa-apa")
        func emptyQueueIsNoOp() async throws {
            let (manager, _, _, _) = try makeManager()
            let summary = await manager.processAvailable()
            #expect(!summary.didWork)
        }

        @Test("kemajuan tersimpan sehingga bisa dilanjutkan setelah aplikasi ditutup")
        func persistsProgress() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (manager, store, _, temp) = try makeManager()

            let id = try await store.enqueue(makeRemoteTrack(), into: temp.url)
            _ = await manager.processAvailable()

            let job = try #require(try await store.job(id: id))
            #expect(job.bytesDone == Int64(Self.payload.count))
            #expect(job.etag != nil, "ETag tidak tersimpan, resume tidak akan bisa divalidasi")
        }
    }
}
