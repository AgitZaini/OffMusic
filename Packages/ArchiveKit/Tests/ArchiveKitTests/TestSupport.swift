import Foundation
import Testing
@testable import ArchiveKit

// Seluruh uji ArchiveKit harus jalan tanpa jaringan. Uji yang benar-benar
// memanggil archive.org ditandai `.tags(.jaringan)` supaya bisa dilewati:
//
//     swift test --skip-tag jaringan
extension Tag {
    @Tag static var jaringan: Self
}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: "json",
            subdirectory: "Fixtures"
        ) else {
            throw FixtureError.notFound(name)
        }
        return try Data(contentsOf: url)
    }

    enum FixtureError: Error, CustomStringConvertible {
        case notFound(String)
        var description: String {
            switch self {
            case .notFound(let name): return "fixture \(name).json tidak ditemukan"
            }
        }
    }
}

/// Membangun `[IAFile]` dari potongan JSON — sekaligus melewati decoder yang
/// sama dengan yang dipakai di produksi, bukan konstruktor buatan uji.
func makeFiles(_ json: String) throws -> [IAFile] {
    try JSONDecoder().decode([IAFile].self, from: Data(json.utf8))
}

/// Mencegat permintaan jaringan supaya seluruh alur `InternetArchiveSource`
/// bisa diuji tanpa menyentuh archive.org.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Response {
        var statusCode: Int = 200
        var headers: [String: String] = [:]
        var body: Data = Data()
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handler: (@Sendable (URLRequest) -> Response)?
    nonisolated(unsafe) private static var capturedRequests: [URLRequest] = []

    static func setHandler(_ handler: @escaping @Sendable (URLRequest) -> Response) {
        lock.withLock {
            self.handler = handler
            self.capturedRequests = []
        }
    }

    static var requests: [URLRequest] {
        lock.withLock { capturedRequests }
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let handler = Self.lock.withLock {
            Self.capturedRequests.append(self.request)
            return Self.handler
        }
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        let stub = handler(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
