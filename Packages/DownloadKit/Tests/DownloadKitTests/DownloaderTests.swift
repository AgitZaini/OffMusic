import Foundation
import Testing
import GRDB
import LibraryKit
import ArchiveKit
@testable import DownloadKit

extension UnduhanSuite {
    @Suite("Pengunduh")
    struct DownloaderTests {

        private func makeFixture(
            body: Data,
            md5: String? = nil,
            sizeBytes: Int? = nil
        ) async throws -> (DownloadStore, DownloadJob, TempFolder) {
            let temp = try TempFolder()
            let store = DownloadStore(database: try LibraryDatabase.inMemory())
            let id = try await store.enqueue(
                makeRemoteTrack(md5: md5, sizeBytes: sizeBytes),
                into: temp.url
            )
            let job = try #require(try await store.job(id: id))
            return (store, job, temp)
        }

        private static let payload = Data((0..<40_000).map { UInt8($0 % 251) })

        // MARK: - Unduhan biasa

        @Test("berkas terunduh utuh dan berpindah ke nama final")
        func downloadsCompleteFile() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(body: Self.payload)

            let downloader = Downloader(session: StubServer.makeSession())
            let outcome = try await downloader.download(job: job)

            #expect(outcome.bytesWritten == Int64(Self.payload.count))
            #expect(!outcome.resumed)

            let written = try Data(contentsOf: URL(fileURLWithPath: job.destinationPath))
            #expect(written == Self.payload)
        }

        /// Tanpa ini, scanner perpustakaan akan mengindeks berkas setengah jadi
        /// sebagai track rusak.
        @Test("berkas .partial dihapus setelah dipindahkan")
        func removesPartialFileWhenDone() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(body: Self.payload)

            _ = try await Downloader(session: StubServer.makeSession()).download(job: job)

            #expect(!FileManager.default.fileExists(atPath: job.temporaryPath))
            #expect(FileManager.default.fileExists(atPath: job.destinationPath))
        }

        @Test("folder tujuan dibuat kalau belum ada")
        func createsDestinationFolders() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(body: Self.payload)

            _ = try await Downloader(session: StubServer.makeSession()).download(job: job)

            // Struktur <Artis>/<Album>/<berkas>.
            let path = job.destinationPath
            #expect(path.contains("Grateful Dead"))
            #expect(path.contains("Cornell 77"))
        }

        @Test("kemajuan dilaporkan selama mengunduh")
        func reportsProgress() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(body: Self.payload)

            let reports = Reports()
            _ = try await Downloader(session: StubServer.makeSession())
                .download(job: job) { done, total in reports.record(done, total) }

            #expect(reports.count > 0)
            #expect(reports.lastDone == Int64(Self.payload.count))
        }

        final class Reports: @unchecked Sendable {
            private let lock = NSLock()
            private var values: [(Int64, Int64?)] = []
            func record(_ done: Int64, _ total: Int64?) { lock.withLock { values.append((done, total)) } }
            var count: Int { lock.withLock { values.count } }
            var lastDone: Int64? { lock.withLock { values.last?.0 } }
        }

        // MARK: - Melanjutkan unduhan

        /// Inti fitur resume: unduhan yang terputus tidak boleh diulang dari nol.
        @Test("unduhan terputus dilanjutkan dari byte terakhir")
        func resumesFromLastByte() async throws {
            // Percobaan pertama putus di tengah jalan.
            StubServer.configure(.init(body: Self.payload, truncateAfter: 15_000))
            let (store, job, _) = try await makeFixture(body: Self.payload)

            let downloader = Downloader(session: StubServer.makeSession())
            await #expect(throws: (any Error).self) {
                try await downloader.download(job: job)
            }

            let partialSize = (try? FileManager.default.attributesOfItem(atPath: job.temporaryPath))
                .flatMap { ($0[.size] as? NSNumber)?.int64Value } ?? 0
            #expect(partialSize > 0, "tidak ada berkas separuh untuk dilanjutkan")
            #expect(partialSize < Int64(Self.payload.count))

            // Simpan ETag seperti yang dilakukan manajer, lalu coba lagi.
            try await store.updateProgress(id: job.id, bytesDone: partialSize, etag: "\"v1\"")
            StubServer.configure(.init(body: Self.payload))
            let resumedJob = try #require(try await store.job(id: job.id))

            let outcome = try await downloader.download(job: resumedJob)

            #expect(outcome.resumed, "unduhan tidak dilanjutkan, melainkan diulang")
            #expect(outcome.bytesWritten == Int64(Self.payload.count))
            #expect(try Data(contentsOf: URL(fileURLWithPath: job.destinationPath)) == Self.payload)

            // Permintaan kedua wajib membawa Range.
            let ranges = StubServer.requests.compactMap { $0.value(forHTTPHeaderField: "Range") }
            #expect(ranges.contains { $0.hasPrefix("bytes=\(partialSize)-") })
        }

        /// Tanpa validasi ETag, melanjutkan berkas yang sudah diganti di server
        /// menghasilkan berkas gado-gado yang ukurannya tetap terlihat benar.
        @Test("berkas yang berubah di server diunduh ulang dari awal")
        func restartsWhenServerFileChanged() async throws {
            StubServer.configure(.init(body: Self.payload, truncateAfter: 12_000))
            let (store, job, _) = try await makeFixture(body: Self.payload)

            let downloader = Downloader(session: StubServer.makeSession())
            _ = try? await downloader.download(job: job)

            let partialSize = (try? FileManager.default.attributesOfItem(atPath: job.temporaryPath))
                .flatMap { ($0[.size] as? NSNumber)?.int64Value } ?? 0
            try await store.updateProgress(id: job.id, bytesDone: partialSize, etag: "\"v1\"")

            // Versi baru di server, dengan ETag berbeda.
            let newPayload = Data((0..<30_000).map { UInt8(($0 &* 7) % 251) })
            StubServer.configure(.init(body: newPayload, etag: "\"v2\""))

            let resumedJob = try #require(try await store.job(id: job.id))
            let outcome = try await downloader.download(job: resumedJob)

            #expect(!outcome.resumed, "melanjutkan berkas yang sudah berubah")
            #expect(try Data(contentsOf: URL(fileURLWithPath: job.destinationPath)) == newPayload)
        }

        @Test("server tanpa dukungan Range mengunduh ulang dari awal")
        func handlesServerWithoutRangeSupport() async throws {
            StubServer.configure(.init(body: Self.payload, supportsRange: false))
            let (_, job, _) = try await makeFixture(body: Self.payload)

            let outcome = try await Downloader(session: StubServer.makeSession()).download(job: job)
            #expect(!outcome.resumed)
            #expect(outcome.supportsRange == false)
        }

        // MARK: - Verifikasi md5

        /// Berkas rusak lebih baik ketahuan sekarang daripada saat diputar.
        @Test("md5 yang tidak cocok membuat unduhan gagal dan berkasnya dibuang")
        func rejectsCorruptDownload() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(
                body: Self.payload, md5: "00000000000000000000000000000000"
            )

            let downloader = Downloader(session: StubServer.makeSession())
            await #expect(throws: DownloadError.self) {
                try await downloader.download(job: job)
            }

            #expect(!FileManager.default.fileExists(atPath: job.destinationPath))
            // Yang separuh juga harus hilang — kalau tidak, percobaan berikutnya
            // akan melanjutkan data yang sudah terbukti salah.
            #expect(!FileManager.default.fileExists(atPath: job.temporaryPath))
        }

        @Test("md5 yang cocok diterima")
        func acceptsMatchingChecksum() async throws {
            StubServer.configure(.init(body: Self.payload))
            let (_, job, _) = try await makeFixture(body: Self.payload, md5: md5Hex(Self.payload))

            let outcome = try await Downloader(session: StubServer.makeSession()).download(job: job)
            #expect(outcome.bytesWritten == Int64(Self.payload.count))
        }

        @Test("md5 dihitung sama untuk berkas dan data")
        func md5MatchesBetweenFileAndData() async throws {
            let temp = try TempFolder()
            let file = temp.url.appendingPathComponent("uji.bin")
            try Self.payload.write(to: file)

            #expect(try Downloader.md5(ofFileAt: file) == md5Hex(Self.payload))
        }

        // MARK: - Kesalahan HTTP

        @Test("status 429 menghasilkan rateLimited beserta Retry-After")
        func honoursRetryAfter() async throws {
            StubServer.configure(.init(forcedStatus: 429, retryAfter: "45"))
            let (_, job, _) = try await makeFixture(body: Data())

            await #expect(throws: DownloadError.rateLimited(retryAfter: 45)) {
                try await Downloader(session: StubServer.makeSession()).download(job: job)
            }
        }

        @Test("status HTTP lain diteruskan apa adanya")
        func propagatesHTTPStatus() async throws {
            StubServer.configure(.init(forcedStatus: 503))
            let (_, job, _) = try await makeFixture(body: Data())

            await #expect(throws: DownloadError.httpStatus(code: 503)) {
                try await Downloader(session: StubServer.makeSession()).download(job: job)
            }
        }

        @Test("kesalahan 4xx dianggap permanen, 5xx tidak", arguments: [
            (404, true), (403, true), (400, true),
            (408, false), (429, false), (500, false), (503, false)
        ])
        func classifiesPermanentErrors(code: Int, expected: Bool) {
            #expect(DownloadError.httpStatus(code: code).isPermanent == expected)
        }
    }
}

@Suite("Backoff")
struct BackoffTests {

    @Test("jeda bertambah secara eksponensial")
    func growsExponentially() {
        let delays = (1...5).map { Backoff.delay(forAttempt: $0, jitter: 1) }
        #expect(delays == [2, 4, 8, 16, 32])
    }

    @Test("jeda dibatasi supaya tidak tumbuh tanpa henti")
    func isCapped() {
        #expect(Backoff.delay(forAttempt: 20, jitter: 1) == Backoff.cap)
    }

    /// Tanpa keacakan, sepuluh unduhan yang gagal bersamaan akan mencoba lagi
    /// pada detik yang sama persis dan membebani server dengan lonjakan.
    @Test("keacakan menyebar percobaan ulang")
    func jitterSpreadsRetries() {
        let low = Backoff.delay(forAttempt: 3, jitter: 0)
        let high = Backoff.delay(forAttempt: 3, jitter: 1)
        #expect(low < high)
        #expect(low >= high / 2)
    }

    @Test("percobaan ke-nol tidak berjeda")
    func zeroAttemptHasNoDelay() {
        #expect(Backoff.delay(forAttempt: 0) == 0)
    }
}
