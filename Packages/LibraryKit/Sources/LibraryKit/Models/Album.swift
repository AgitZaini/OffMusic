import Foundation
import GRDB

/// Ringkasan album untuk tampilan grid, dibaca lewat view `v_albums`.
public struct Album: Sendable, Equatable, Identifiable, FetchableRecord {
    public let id: Int64
    public let title: String
    public let year: Int?
    public let artworkPath: String?
    public let isCompilation: Bool
    public let artistName: String?
    public let trackCount: Int
    public let totalDurationMS: Int

    /// Berapa banyak track album ini yang sudah ada di disk. Bisa lebih kecil
    /// dari `trackCount` kalau sebagian masih hasil pencarian yang disimpan.
    public let offlineCount: Int

    /// Album lengkap tersedia offline.
    public var isFullyOffline: Bool { trackCount > 0 && offlineCount == trackCount }

    /// Sebagian sudah diunduh, sebagian belum — dipakai UI untuk menandai
    /// album yang unduhannya belum tuntas.
    public var isPartiallyOffline: Bool { offlineCount > 0 && offlineCount < trackCount }

    public init(row: Row) {
        id = row["id"]
        title = row["title"]
        year = row["year"]
        artworkPath = row["artwork_path"]
        isCompilation = (row["is_compilation"] as Int? ?? 0) != 0
        artistName = row["artist_name"]
        trackCount = row["track_count"] ?? 0
        totalDurationMS = row["total_duration_ms"] ?? 0
        offlineCount = row["offline_count"] ?? 0
    }
}

public struct Artist: Sendable, Equatable, Identifiable, FetchableRecord {
    public let id: Int64
    public let name: String
    public let sortName: String

    public init(row: Row) {
        id = row["id"]
        name = row["name"]
        sortName = row["sort_name"]
    }
}
