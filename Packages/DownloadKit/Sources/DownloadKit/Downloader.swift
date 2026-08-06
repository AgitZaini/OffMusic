import Foundation
import CryptoKit

/// Mengunduh satu berkas, dengan dukungan melanjutkan unduhan yang terputus.
///
/// Memakai `URLSessionDownloadTask` lewat delegate, bukan `session.bytes(for:)`.
/// Ini bukan pilihan gaya: `URLSessionConfiguration.background` — wajib supaya
/// unduhan bertahan saat aplikasi iOS di latar — hanya mendukung download dan
/// upload task, bukan data task yang dipakai `bytes(for:)` di baliknya.
public struct Downloader: Sendable {

    public struct Outcome: Sendable, Equatable {
        public let bytesWritten: Int64
        public let etag: String?
        public let supportsRange: Bool
        /// `true` kalau unduhan melanjutkan berkas separuh yang sudah ada.
        public let resumed: Bool
    }

    private let session: URLSession
    private let userAgent: String

    public init(
        session: URLSession = .shared,
        userAgent: String = "OffMusic/0.1 (pemutar musik offline untuk macOS)"
    ) {
        self.session = session
        self.userAgent = userAgent
    }

    // MARK: - Mengunduh

    /// Mengunduh ke `temporaryPath`, lalu memindahkannya ke `destinationPath`.
    ///
    /// Urutan itu penting: scanner perpustakaan mengindeks apa pun yang
    /// berekstensi audio, jadi berkas setengah jadi yang sudah bernama final
    /// akan masuk perpustakaan sebagai track rusak.
    public func download(
        job: DownloadJob,
        onProgress: (@Sendable (Int64, Int64?) -> Void)? = nil
    ) async throws -> Outcome {
        guard let url = URL(string: job.url) else {
            throw DownloadError.invalidURL(fileName: job.fileName)
        }

        let fileManager = FileManager.default
        let temporary = URL(fileURLWithPath: job.temporaryPath)
        let destination = URL(fileURLWithPath: job.destinationPath)

        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )

        // Berapa banyak yang sudah ada di disk menentukan apakah bisa dilanjutkan.
        let existingBytes = (try? fileManager.attributesOfItem(atPath: temporary.path))
            .flatMap { ($0[.size] as? NSNumber)?.int64Value } ?? 0

        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let wantsResume = existingBytes > 0 && job.supportsRange
        if wantsResume {
            request.setValue("bytes=\(existingBytes)-", forHTTPHeaderField: "Range")
            // ETag memastikan berkas di server belum berubah sejak potongan
            // pertama diunduh. Tanpa validasi ini, melanjutkan berkas yang sudah
            // diganti menghasilkan berkas gado-gado yang tetap lolos ukuran.
            if let etag = job.etag {
                request.setValue(etag, forHTTPHeaderField: "If-Range")
            }
        }

        // Sesi khusus untuk permintaan ini, dengan delegate yang menangani satu
        // task saja.
        //
        // ponytail: satu sesi ringan per unduhan, bukan satu sesi terbagi
        // berumur panjang dengan tabel task->continuation dan lock bersama —
        // dengan begitu tidak ada state bersama sama sekali di antara unduhan
        // yang berjalan bersamaan (paling banyak dua, lihat
        // DownloadManager.defaultConcurrency), jadi tidak ada yang perlu
        // dikunci. Upgrade ke satu sesi latar bertahan-lama dengan identifier
        // tetap kalau nanti benar-benar menyambungkan
        // application(_:handleEventsForBackgroundURLSession:) supaya unduhan
        // bertahan setelah aplikasi ditutup paksa oleh sistem — itu pekerjaan
        // shell aplikasi, bukan paket ini.
        let delegate = DownloadTaskDelegate(existingBytes: existingBytes, onProgress: onProgress)
        let taskSession = URLSession(
            configuration: session.configuration, delegate: delegate, delegateQueue: nil
        )
        defer { taskSession.finishTasksAndInvalidate() }

        let (tempFile, http) = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>) in
            delegate.continuation = continuation
            taskSession.downloadTask(with: request).resume()
        }
        // Berkas yang dipindahkan delegate ke lokasi kita sendiri harus
        // dibersihkan di setiap jalur keluar, kecuali yang benar-benar dipakai
        // jadi hasil akhir.
        var tempFileConsumed = false
        defer { if !tempFileConsumed { try? fileManager.removeItem(at: tempFile) } }

        switch http.statusCode {
        case 429:
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw DownloadError.rateLimited(retryAfter: retryAfter)
        case 200, 206:
            break
        case 416:
            // Rentang di luar jangkauan: berkas separuh kita sudah sama panjang
            // atau lebih panjang dari yang ada di server. Mulai ulang bersih.
            try? fileManager.removeItem(at: temporary)
            throw DownloadError.resumeRejected
        default:
            throw DownloadError.httpStatus(code: http.statusCode)
        }

        // Server boleh mengabaikan Range dan mengirim 200 — dalam kasus itu
        // isinya berkas utuh, jadi yang separuh harus dibuang.
        let isResuming = http.statusCode == 206 && wantsResume
        let etag = http.value(forHTTPHeaderField: "ETag")
        let supportsRange = http.value(forHTTPHeaderField: "Accept-Ranges")?.contains("bytes") == true
            || http.statusCode == 206

        if isResuming {
            // Disambung ke `.partial` yang sudah ada, per potongan — bukan
            // dimuat sekaligus ke memori, sama seperti md5(ofFileAt:) di bawah.
            let handle = try FileHandle(forWritingTo: temporary)
            defer { try? handle.close() }
            try handle.seekToEnd()
            let source = try FileHandle(forReadingFrom: tempFile)
            defer { try? source.close() }
            while let chunk = try source.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                try handle.write(contentsOf: chunk)
            }
        } else {
            if fileManager.fileExists(atPath: temporary.path) {
                try fileManager.removeItem(at: temporary)
            }
            try fileManager.moveItem(at: tempFile, to: temporary)
            tempFileConsumed = true
        }

        let written = (try? fileManager.attributesOfItem(atPath: temporary.path))
            .flatMap { ($0[.size] as? NSNumber)?.int64Value } ?? 0
        let expectedTotal = Self.totalBytes(from: http, alreadyHave: isResuming ? existingBytes : 0)
        onProgress?(written, expectedTotal)

        if let expectedMD5 = job.expectedMD5, !expectedMD5.isEmpty {
            let actual = try Self.md5(ofFileAt: temporary)
            guard actual.caseInsensitiveCompare(expectedMD5) == .orderedSame else {
                // Berkas rusak lebih baik ketahuan sekarang daripada saat
                // diputar — dan yang separuh harus dibuang, kalau tidak
                // percobaan berikutnya akan melanjutkan data yang salah.
                try? fileManager.removeItem(at: temporary)
                throw DownloadError.checksumMismatch(expected: expectedMD5, actual: actual)
            }
        }

        // Baru sekarang berkasnya boleh bernama final.
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: temporary, to: destination)

        return Outcome(
            bytesWritten: written,
            etag: etag,
            supportsRange: supportsRange,
            resumed: isResuming
        )
    }

    /// Ukuran total berkas.
    ///
    /// Pada respons 206, `Content-Length` hanya sepanjang potongan yang dikirim,
    /// bukan seluruh berkas — totalnya ada di `Content-Range`.
    static func totalBytes(from response: HTTPURLResponse, alreadyHave: Int64) -> Int64? {
        if let range = response.value(forHTTPHeaderField: "Content-Range"),
           let slash = range.lastIndex(of: "/"),
           let total = Int64(range[range.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
            return total
        }
        let length = response.expectedContentLength
        guard length > 0 else { return nil }
        return alreadyHave + length
    }

    /// md5 dihitung secara mengalir, sepotong demi sepotong.
    ///
    /// Memuat seluruh berkas ke memori akan memakan ratusan megabyte untuk satu
    /// rekaman konser panjang.
    static func md5OfData(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func md5(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = Insecure.MD5()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Menjembatani `URLSessionDownloadDelegate` ke async/await.
///
/// Harus berupa `NSObject`: itu satu-satunya cara menerima callback delegate
/// `URLSession`. Menangani tepat satu task — lihat catatan "ponytail" di
/// `Downloader.download(job:)` soal kenapa tidak dibagi antar-unduhan.
private final class DownloadTaskDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {

    private let lock = NSLock()
    private let existingBytes: Int64
    private let onProgress: (@Sendable (Int64, Int64?) -> Void)?
    private var _continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>?

    var continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>? {
        get { lock.lock(); defer { lock.unlock() }; return _continuation }
        set { lock.lock(); defer { lock.unlock() }; _continuation = newValue }
    }

    init(existingBytes: Int64, onProgress: (@Sendable (Int64, Int64?) -> Void)?) {
        self.existingBytes = existingBytes
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let http = downloadTask.response as? HTTPURLResponse else { return }
        let alreadyHave = http.statusCode == 206 ? existingBytes : 0
        let total = Downloader.totalBytes(from: http, alreadyHave: alreadyHave)
        onProgress?(alreadyHave + totalBytesWritten, total)
    }

    /// **Wajib memindahkan berkas sebelum method ini kembali** — sistem
    /// menghapus lokasi sementaranya segera setelahnya. Dipindah ke lokasi
    /// milik sendiri di folder temp; pemanggil di `download(job:)` yang
    /// memutuskan apakah itu menjadi berkas final atau disambung ke `.partial`
    /// yang sudah ada.
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let http = downloadTask.response as? HTTPURLResponse else {
            resume(.failure(DownloadError.network(reason: "respons bukan HTTP")))
            return
        }

        let ownCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("offmusic-unduhan-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: ownCopy)
        } catch {
            resume(.failure(error))
            return
        }
        resume(.success((ownCopy, http)))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // Sukses ditangani lewat didFinishDownloadingTo; method ini tetap
        // dipanggil setelahnya dengan error == nil, jadi diamkan di sana.
        guard let error else { return }
        resume(.failure(DownloadError.network(reason: error.localizedDescription)))
    }

    private func resume(_ result: Result<(URL, HTTPURLResponse), Error>) {
        lock.lock()
        let pending = _continuation
        _continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }
}
