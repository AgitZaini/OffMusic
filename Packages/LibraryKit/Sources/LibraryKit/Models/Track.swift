import Foundation
import GRDB

/// Satu track sebagaimana dibaca lewat view `v_tracks`.
///
/// UI selalu memakai tipe ini dan tidak pernah menyentuh tabel `tracks` mentah:
/// view sudah menggabungkan artist dan album serta menghitung `isOffline`,
/// sehingga tidak ada tempat di UI yang perlu tahu track berasal dari
/// pemindaian lokal atau hasil unduhan Internet Archive.
public struct Track: Sendable, Equatable, Identifiable, FetchableRecord {
    public let id: Int64
    public let title: String
    public let trackNo: Int?
    public let discNo: Int?
    public let durationMS: Int
    public let year: Int?
    public let genre: String?

    /// **Boleh nil.** nil berarti track sudah dikenal tapi audionya belum ada di
    /// disk — hasil pencarian Internet Archive yang disimpan. Jangan pernah
    /// mengasumsikan kolom ini terisi; setiap jalur pemutaran wajib memeriksanya
    /// lebih dulu lewat `playableURL()`.
    public let filePath: String?

    public let isFavorite: Bool
    public let playCount: Int
    public let lastPlayedAt: Date?

    public let source: String
    public let license: String?
    public let attribution: String?

    public let artistID: Int64?
    public let artistName: String?
    public let albumID: Int64?
    public let albumTitle: String?
    public let artworkPath: String?

    /// Kolom turunan dari view: `file_path IS NOT NULL`.
    public var isOffline: Bool { filePath != nil }

    /// Satu-satunya jalan yang benar menuju berkas audio.
    ///
    /// Melempar, bukan mengembalikan nil, supaya pemanggil tidak bisa diam-diam
    /// mengabaikan bedanya "belum diunduh" dan "berkasnya hilang" — keduanya
    /// butuh pesan berbeda ke pengguna.
    public func playableURL(fileManager: FileManager = .default) throws -> URL {
        guard let filePath else {
            throw LibraryError.trackNotDownloaded(title: title)
        }
        guard fileManager.fileExists(atPath: filePath) else {
            throw LibraryError.fileMissing(path: filePath)
        }
        return URL(fileURLWithPath: filePath)
    }

    /// Kredit yang wajib ditampilkan kalau lisensinya mensyaratkan atribusi.
    public var requiresAttribution: Bool {
        guard let license else { return false }
        return !["publicdomain", "CC0-1.0"].contains(license)
    }

    /// Dipakai uji, pratinjau SwiftUI, dan lapisan yang membangun `Track`
    /// tanpa membaca database.
    public init(
        id: Int64,
        title: String,
        trackNo: Int? = nil,
        discNo: Int? = nil,
        durationMS: Int = 0,
        year: Int? = nil,
        genre: String? = nil,
        filePath: String? = nil,
        isFavorite: Bool = false,
        playCount: Int = 0,
        lastPlayedAt: Date? = nil,
        source: String = "local",
        license: String? = nil,
        attribution: String? = nil,
        artistID: Int64? = nil,
        artistName: String? = nil,
        albumID: Int64? = nil,
        albumTitle: String? = nil,
        artworkPath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.trackNo = trackNo
        self.discNo = discNo
        self.durationMS = durationMS
        self.year = year
        self.genre = genre
        self.filePath = filePath
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.lastPlayedAt = lastPlayedAt
        self.source = source
        self.license = license
        self.attribution = attribution
        self.artistID = artistID
        self.artistName = artistName
        self.albumID = albumID
        self.albumTitle = albumTitle
        self.artworkPath = artworkPath
    }

    public init(row: Row) {
        id = row["id"]
        title = row["title"]
        trackNo = row["track_no"]
        discNo = row["disc_no"]
        durationMS = row["duration_ms"] ?? 0
        year = row["year"]
        genre = row["genre"]
        filePath = row["file_path"]
        isFavorite = (row["is_favorite"] as Int? ?? 0) != 0
        playCount = row["play_count"] ?? 0
        lastPlayedAt = (row["last_played_at"] as Int64?).map {
            Date(timeIntervalSince1970: TimeInterval($0))
        }
        source = row["source"] ?? "local"
        license = row["license"]
        attribution = row["attribution"]
        artistID = row["artist_id"]
        artistName = row["artist_name"]
        albumID = row["album_id"]
        albumTitle = row["album_title"]
        artworkPath = row["artwork_path"]
    }
}

/// Data untuk menyisipkan atau memperbarui satu track.
///
/// Dipakai baik oleh scanner perpustakaan lokal maupun oleh DownloadKit setelah
/// unduhan selesai — keduanya menghasilkan baris `tracks` yang bentuknya sama.
public struct TrackDraft: Sendable, Equatable {
    public var title: String
    public var artistName: String?
    public var albumTitle: String?
    /// Album artist, **bukan** track artist. Inilah yang mencegah kompilasi
    /// "Various Artists" pecah berantakan saat dikelompokkan.
    public var albumArtistName: String?

    public var trackNo: Int?
    public var discNo: Int?
    public var durationMS: Int
    public var year: Int?
    public var genre: String?

    /// nil berarti track dikenal tapi belum ada di disk.
    public var filePath: String?
    public var fileSize: Int64?
    public var fileMTime: Date?
    public var contentHash: String?

    public var codec: String?
    public var bitrate: Int?
    public var sampleRate: Int?
    public var channels: Int?

    public var source: String
    public var sourceID: String?
    public var sourceFile: String?
    public var sourceURL: String?
    public var license: String?
    public var attribution: String?

    public var isCompilation: Bool

    public init(
        title: String,
        artistName: String? = nil,
        albumTitle: String? = nil,
        albumArtistName: String? = nil,
        trackNo: Int? = nil,
        discNo: Int? = nil,
        durationMS: Int = 0,
        year: Int? = nil,
        genre: String? = nil,
        filePath: String? = nil,
        fileSize: Int64? = nil,
        fileMTime: Date? = nil,
        contentHash: String? = nil,
        codec: String? = nil,
        bitrate: Int? = nil,
        sampleRate: Int? = nil,
        channels: Int? = nil,
        source: String = "local",
        sourceID: String? = nil,
        sourceFile: String? = nil,
        sourceURL: String? = nil,
        license: String? = nil,
        attribution: String? = nil,
        isCompilation: Bool = false
    ) {
        self.title = title
        self.artistName = artistName
        self.albumTitle = albumTitle
        self.albumArtistName = albumArtistName
        self.trackNo = trackNo
        self.discNo = discNo
        self.durationMS = durationMS
        self.year = year
        self.genre = genre
        self.filePath = filePath
        self.fileSize = fileSize
        self.fileMTime = fileMTime
        self.contentHash = contentHash
        self.codec = codec
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.channels = channels
        self.source = source
        self.sourceID = sourceID
        self.sourceFile = sourceFile
        self.sourceURL = sourceURL
        self.license = license
        self.attribution = attribution
        self.isCompilation = isCompilation
    }
}
