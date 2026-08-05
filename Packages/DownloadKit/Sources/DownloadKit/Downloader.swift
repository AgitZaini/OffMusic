import Foundation
import CryptoKit

/// Mengunduh satu berkas, dengan dukungan melanjutkan unduhan yang terputus.
public struct Downloader: Sendable {

    public struct Outcome: Sendable, Equatable {
        public let bytesWritten: Int64
        public let etag: String?
        public let supportsRange: Bool
        /// `true` kalau unduhan melanjutkan berkas separuh yang sudah ada.
        public let resumed: Bool
    }

    /// Data ditulis ke disk per potongan sebesar ini, bukan per byte.
    static let bufferSize = 64 * 1024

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

        let (bytes, response) = try await start(request)
        guard let http = response as? HTTPURLResponse else {
            throw DownloadError.network(reason: "respons bukan HTTP")
        }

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

        let expectedTotal = Self.totalBytes(from: http, alreadyHave: isResuming ? existingBytes : 0)

        if !isResuming {
            try? fileManager.removeItem(at: temporary)
            fileManager.createFile(atPath: temporary.path, contents: nil)
        }

        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        if isResuming {
            try handle.seekToEnd()
        }

        var written: Int64 = isResuming ? existingBytes : 0
        var buffer = Data()
        buffer.reserveCapacity(Self.bufferSize)

        do {
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= Self.bufferSize {
                    try handle.write(contentsOf: buffer)
                    written += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    onProgress?(written, expectedTotal)
                }
            }
        } catch {
            // Sisa buffer tetap ditulis sebelum melempar.
            //
            // Kalau tidak, setiap sambungan yang putus membuang sampai satu
            // buffer penuh data yang sudah berhasil diunduh — dan unduhan yang
            // putus sebelum buffer pertama terisi kehilangan **semuanya**,
            // sehingga tidak ada titik untuk melanjutkan sama sekali.
            if !buffer.isEmpty {
                try? handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
            }
            try? handle.close()
            onProgress?(written, expectedTotal)
            throw DownloadError.network(reason: error.localizedDescription)
        }

        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
        }
        try handle.close()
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

    private func start(_ request: URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) {
        do {
            return try await session.bytes(for: request)
        } catch {
            throw DownloadError.network(reason: error.localizedDescription)
        }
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
