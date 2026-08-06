import Foundation
import Testing
import LibraryKit
import ArchiveKit
@testable import DownloadKit

/// Induk bagi semua suite yang memakai `StubServer`.
///
/// `StubServer` menyimpan konfigurasinya sebagai state statis — URLProtocol
/// didaftarkan per kelas, bukan per instance. `.serialized` pada satu suite
/// hanya menyerialkan isi suite itu; suite yang berbeda tetap berjalan paralel
/// dan saling menimpa konfigurasi. Menyarangkan semuanya di bawah satu induk
/// yang serialized menutup celah itu.
@Suite("Unduhan", .serialized)
struct UnduhanSuite {}

/// Server tiruan yang benar-benar melayani `Range`, `ETag`, dan `Retry-After`.
///
/// Menguji resume dengan mock yang hanya mengembalikan seluruh berkas tidak ada
/// gunanya — justru perilaku potongan-sebagian itulah yang paling mudah salah.
final class StubServer: URLProtocol, @unchecked Sendable {

    struct Behaviour: Sendable {
        var body: Data = Data()
        var etag: String? = "\"v1\""
        var supportsRange = true
        /// Kalau diisi, semua permintaan dibalas status ini alih-alih data.
        var forcedStatus: Int?
        var retryAfter: String?
        /// Memutus sambungan setelah sekian byte, meniru unduhan yang terputus.
        var truncateAfter: Int?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var behaviour = Behaviour()
    nonisolated(unsafe) private static var requestLog: [URLRequest] = []

    static func configure(_ behaviour: Behaviour) {
        lock.withLock {
            self.behaviour = behaviour
            self.requestLog = []
        }
    }

    static var requests: [URLRequest] { lock.withLock { requestLog } }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubServer.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let behaviour = Self.lock.withLock {
            Self.requestLog.append(self.request)
            return Self.behaviour
        }

        if let status = behaviour.forcedStatus {
            var headers: [String: String] = [:]
            if let retryAfter = behaviour.retryAfter { headers["Retry-After"] = retryAfter }
            respond(status: status, headers: headers, body: Data())
            return
        }

        let rangeHeader = request.value(forHTTPHeaderField: "Range")
        let ifRange = request.value(forHTTPHeaderField: "If-Range")

        // If-Range yang tidak cocok berarti berkas di server sudah berubah:
        // server wajib mengirim berkas utuh, bukan potongan.
        let etagMatches = ifRange == nil || ifRange == behaviour.etag

        var status = 200
        var body = behaviour.body
        var headers: [String: String] = [:]
        if let etag = behaviour.etag { headers["ETag"] = etag }
        if behaviour.supportsRange { headers["Accept-Ranges"] = "bytes" }

        if let rangeHeader, behaviour.supportsRange, etagMatches,
           let start = Self.parseRangeStart(rangeHeader) {
            guard start < behaviour.body.count else {
                respond(status: 416, headers: headers, body: Data())
                return
            }
            body = behaviour.body.subdata(in: start..<behaviour.body.count)
            status = 206
            headers["Content-Range"] = "bytes \(start)-\(behaviour.body.count - 1)/\(behaviour.body.count)"
        }

        if let truncateAfter = behaviour.truncateAfter, truncateAfter < body.count {
            body = body.prefix(truncateAfter)
            respond(status: status, headers: headers, body: body, thenFail: true)
            return
        }

        respond(status: status, headers: headers, body: body)
    }

    private func respond(
        status: Int,
        headers: [String: String],
        body: Data,
        thenFail: Bool = false
    ) {
        var headers = headers
        // Pada kasus putus, panjang yang diiklankan tetap panjang penuh —
        // itulah yang membuat sambungannya terlihat "terputus di tengah".
        headers["Content-Length"] = String(headers["Content-Range"] == nil
                                           ? body.count : body.count)

        let response = HTTPURLResponse(
            url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)

        // Dikirim bertahap dengan jeda kecil, bukan sekali tarikan. Kalau data
        // dan error datang dalam satu putaran runloop, URLSession membuang
        // datanya — dan uji resume jadi tidak pernah punya berkas separuh untuk
        // dilanjutkan, padahal sambungan sungguhan menyerahkan byte-nya lebih
        // dulu.
        let chunkSize = 8 * 1024
        var offset = 0
        while offset < body.count {
            let end = min(offset + chunkSize, body.count)
            client?.urlProtocol(self, didLoad: body.subdata(in: offset..<end))
            offset = end
            Thread.sleep(forTimeInterval: 0.002)
        }

        if thenFail {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    static func parseRangeStart(_ header: String) -> Int? {
        guard let equals = header.firstIndex(of: "=") else { return nil }
        let spec = header[header.index(after: equals)...]
        let start = spec.prefix { $0.isNumber }
        return Int(start)
    }
}

// MARK: - Perkakas bersama

/// Folder sementara yang membersihkan dirinya sendiri.
final class TempFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OffMusicUnduh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

func makeRemoteTrack(
    identifier: String = "gd1977-05-08",
    fileName: String = "d1t01.flac",
    title: String = "Bertha",
    md5: String? = nil,
    sizeBytes: Int? = nil,
    license: License = License.parse("http://creativecommons.org/licenses/by/4.0/")
) -> RemoteTrack {
    RemoteTrack(
        itemIdentifier: identifier,
        fileName: fileName,
        title: title,
        artist: "Grateful Dead",
        album: "Cornell 77",
        albumArtist: "Grateful Dead",
        trackNo: 1,
        durationMS: 351_400,
        sizeBytes: sizeBytes,
        md5: md5,
        license: license,
        attribution: "Grateful Dead — “Cornell 77” (\(license.code)). Sumber: https://archive.org/details/\(identifier)"
    )
}

func md5Hex(_ data: Data) -> String {
    Downloader.md5OfData(data)
}

extension Tag {
    @Tag static var jaringan: Self
}
