import Foundation

// Protokol dan model domain untuk sumber musik berlisensi terbuka.
//
// Model di berkas ini sengaja tidak tahu apa-apa tentang database. ArchiveKit
// mengembalikan RemoteTrack; DownloadKit yang memetakannya ke baris tabel.
// Itulah yang membuat penambahan sumber baru (Jamendo, FMA) nanti cukup satu
// berkas implementasi MusicSource.

// MARK: - Protokol

public protocol MusicSource: Sendable {
    /// Nilai yang masuk ke kolom `tracks.source`, misalnya `"archive_org"`.
    var sourceIdentifier: String { get }

    /// Nama untuk ditampilkan ke pengguna.
    var displayName: String { get }

    /// Cari item. `page` dimulai dari 1.
    func search(query: String, page: Int) async throws -> SearchResults

    /// Ambil daftar track yang bisa diunduh dari satu item.
    func tracks(
        forItem identifier: String,
        quality: QualityPreference
    ) async throws -> [RemoteTrack]
}

public extension MusicSource {
    func search(query: String) async throws -> SearchResults {
        try await search(query: query, page: 1)
    }

    func tracks(forItem identifier: String) async throws -> [RemoteTrack] {
        try await tracks(forItem: identifier, quality: .balanced)
    }
}

// MARK: - Preferensi kualitas

/// Menentukan varian mana yang dipilih ketika satu track logis punya beberapa
/// berkas (asli plus derivative dengan bitrate berbeda).
public enum QualityPreference: String, Sendable, CaseIterable {
    /// Utamakan lossless (FLAC, WAV, AIFF, Shorten).
    case lossless
    /// Utamakan lossy terbaik — ukuran wajar, kualitas masih bagus.
    case balanced
    /// Berkas terkecil, apa pun formatnya.
    case smallest
}

// MARK: - Hasil pencarian

public struct SearchResults: Sendable, Equatable {
    public let items: [RemoteItem]
    public let totalFound: Int
    public let page: Int

    /// `advancedsearch.php` hanya melayani hasil terurut sampai baris ke-10.000.
    /// Di atas itu perlu endpoint `scrape` yang berbasis cursor.
    public let reachedPaginationLimit: Bool

    public init(items: [RemoteItem], totalFound: Int, page: Int, reachedPaginationLimit: Bool) {
        self.items = items
        self.totalFound = totalFound
        self.page = page
        self.reachedPaginationLimit = reachedPaginationLimit
    }
}

/// Satu item hasil pencarian. Belum memuat daftar berkas — itu butuh
/// permintaan terpisah ke endpoint `/metadata`.
public struct RemoteItem: Sendable, Equatable, Identifiable {
    public let identifier: String
    public let title: String
    public let creator: String?
    public let collections: [String]
    public let year: Int?
    public let license: License
    public let downloads: Int?

    public var id: String { identifier }

    /// URL halaman item, untuk tautan "sumber" yang wajib ditampilkan pada
    /// track berlisensi CC-BY.
    public var detailURL: URL? {
        URL(string: "https://archive.org/details/\(identifier)")
    }

    public init(
        identifier: String,
        title: String,
        creator: String? = nil,
        collections: [String] = [],
        year: Int? = nil,
        license: License = .unknown,
        downloads: Int? = nil
    ) {
        self.identifier = identifier
        self.title = title
        self.creator = creator
        self.collections = collections
        self.year = year
        self.license = license
        self.downloads = downloads
    }
}

// MARK: - Track

/// Satu berkas audio yang siap diunduh, lengkap dengan metadatanya.
///
/// `title` selalu terisi: kalau item tidak punya metadata sama sekali, ia jatuh
/// ke nama berkas yang dirapikan. `trackNo` boleh nil — track tanpa nomor
/// diurutkan di akhir, bukan di awal.
public struct RemoteTrack: Sendable, Equatable, Identifiable {
    /// Identifier item Internet Archive → `tracks.source_id`.
    public let itemIdentifier: String
    /// Nama berkas di dalam item → `tracks.source_file`.
    public let fileName: String

    public let title: String
    public let artist: String?
    public let album: String?
    public let albumArtist: String?
    public let trackNo: Int?
    public let discNo: Int?
    public let durationMS: Int?
    public let genre: String?
    public let year: Int?

    public let format: String?
    public let sizeBytes: Int?
    /// Dipakai memverifikasi berkas setelah unduhan selesai.
    public let md5: String?

    public let license: License
    /// Teks kredit yang WAJIB ditampilkan untuk lisensi yang mensyaratkannya.
    public let attribution: String

    public var id: String { "\(itemIdentifier)/\(fileName)" }

    /// Selalu lewat `archive.org/download/...`, jangan langsung ke
    /// `server`/`dir` dari respons metadata — server penyimpanan bisa berpindah.
    ///
    /// Nama berkas di-percent-encode karena banyak yang mengandung spasi,
    /// tanda kurung, koma, dan tanda kutip.
    public var downloadURL: URL? {
        let encoded = fileName.addingPercentEncoding(
            withAllowedCharacters: .iaPathSegment
        ) ?? fileName
        return URL(string: "https://archive.org/download/\(itemIdentifier)/\(encoded)")
    }

    public init(
        itemIdentifier: String,
        fileName: String,
        title: String,
        artist: String? = nil,
        album: String? = nil,
        albumArtist: String? = nil,
        trackNo: Int? = nil,
        discNo: Int? = nil,
        durationMS: Int? = nil,
        genre: String? = nil,
        year: Int? = nil,
        format: String? = nil,
        sizeBytes: Int? = nil,
        md5: String? = nil,
        license: License = .unknown,
        attribution: String = ""
    ) {
        self.itemIdentifier = itemIdentifier
        self.fileName = fileName
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.trackNo = trackNo
        self.discNo = discNo
        self.durationMS = durationMS
        self.genre = genre
        self.year = year
        self.format = format
        self.sizeBytes = sizeBytes
        self.md5 = md5
        self.license = license
        self.attribution = attribution
    }
}

extension CharacterSet {
    /// Sama seperti `.urlPathAllowed`, tapi tanpa `/` — nama berkas tidak boleh
    /// memecah struktur path URL.
    static let iaPathSegment: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/")
        return set
    }()
}

// MARK: - Error

public enum MusicSourceError: LocalizedError, Equatable {
    /// Item tidak ada. Internet Archive mengembalikan `{}` dengan status 200
    /// untuk kasus ini, bukan 404 — jadi ini hasil pemeriksaan isi, bukan status.
    case notFound(identifier: String)

    /// Item ada, tapi tidak memuat satu pun berkas audio. Sengaja dibedakan
    /// dari `notFound` supaya pesan ke pengguna tepat.
    case noAudioFiles(identifier: String)

    case network(description: String)
    case httpStatus(code: Int)
    case rateLimited(retryAfter: TimeInterval?)
    case decoding(description: String)
    case invalidQuery(reason: String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let identifier):
            return "Item “\(identifier)” tidak ditemukan di Internet Archive."
        case .noAudioFiles(let identifier):
            return "Item “\(identifier)” tidak memuat berkas audio yang bisa diunduh."
        case .network(let description):
            return "Gagal menghubungi Internet Archive: \(description)"
        case .httpStatus(let code):
            return "Internet Archive membalas dengan status \(code)."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Terlalu banyak permintaan. Coba lagi dalam \(Int(retryAfter)) detik."
            }
            return "Terlalu banyak permintaan ke Internet Archive. Coba lagi sebentar."
        case .decoding(let description):
            return "Respons Internet Archive tidak bisa dibaca: \(description)"
        case .invalidQuery(let reason):
            return "Pencarian tidak valid: \(reason)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .network, .rateLimited, .httpStatus:
            return "Periksa koneksi internet lalu coba lagi."
        case .notFound, .noAudioFiles:
            return "Coba kata kunci pencarian yang lain."
        case .decoding, .invalidQuery:
            return nil
        }
    }
}
