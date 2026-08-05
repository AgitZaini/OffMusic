import Foundation
import GRDB

/// Satu pekerjaan unduhan, memetakan satu baris tabel `downloads`.
///
/// Tabelnya menyimpan URL dan nama berkasnya **sendiri**, bukan hanya foreign
/// key ke `tracks`. Ini disengaja: kalau pengguna menghapus track saat
/// unduhannya sedang berjalan, antriannya tidak ikut rusak dan pekerjaan tetap
/// bisa diselesaikan atau dibatalkan dengan rapi.
public struct DownloadJob: Sendable, Equatable, Identifiable, FetchableRecord {

    public enum Status: String, Sendable, CaseIterable {
        case queued, downloading, paused, completed, failed, cancelled
    }

    public let id: Int64
    public let trackID: Int64?

    public let source: String
    public let identifier: String
    public let fileName: String
    public let url: String
    public let displayTitle: String

    public let destinationPath: String
    /// Berkas ditulis ke sini dulu, baru di-`rename` setelah selesai. Tanpa itu,
    /// scanner akan mengindeks berkas setengah jadi sebagai track rusak.
    public let temporaryPath: String

    public let status: Status
    public let priority: Int

    public let bytesTotal: Int64?
    public let bytesDone: Int64
    public let supportsRange: Bool
    public let etag: String?

    public let attempts: Int
    public let maxAttempts: Int
    public let nextRetryAt: Date?
    public let errorMessage: String?

    /// md5 dari respons metadata Internet Archive, untuk diverifikasi setelah
    /// unduhan selesai.
    public let expectedMD5: String?

    public var progress: Double {
        guard let bytesTotal, bytesTotal > 0 else { return 0 }
        return min(1, Double(bytesDone) / Double(bytesTotal))
    }

    public var isActive: Bool {
        status == .queued || status == .downloading
    }

    public init(row: Row) {
        id = row["id"]
        trackID = row["track_id"]
        source = row["source"] ?? "archive_org"
        identifier = row["identifier"]
        fileName = row["file_name"]
        url = row["url"]
        displayTitle = row["display_title"]
        destinationPath = row["dest_path"]
        temporaryPath = row["temp_path"]
        status = Status(rawValue: row["status"] ?? "queued") ?? .queued
        priority = row["priority"] ?? 0
        bytesTotal = row["bytes_total"]
        bytesDone = row["bytes_done"] ?? 0
        supportsRange = (row["supports_range"] as Int? ?? 1) != 0
        etag = row["etag"]
        attempts = row["attempts"] ?? 0
        maxAttempts = row["max_attempts"] ?? 5
        nextRetryAt = (row["next_retry_at"] as Int64?).map {
            Date(timeIntervalSince1970: TimeInterval($0))
        }
        errorMessage = row["error_message"]
        expectedMD5 = row["expected_md5"]
    }
}

/// Menghitung jeda sebelum percobaan berikutnya.
///
/// Backoff eksponensial dengan sedikit keacakan. Keacakannya bukan hiasan:
/// tanpa itu, sepuluh unduhan yang gagal bersamaan akan mencoba lagi pada detik
/// yang sama persis dan membebani server dengan lonjakan berulang — dan
/// Internet Archive adalah organisasi nirlaba.
public enum Backoff {

    public static let base: TimeInterval = 2
    public static let cap: TimeInterval = 300

    public static func delay(
        forAttempt attempt: Int,
        jitter: Double = Double.random(in: 0...1)
    ) -> TimeInterval {
        guard attempt > 0 else { return 0 }
        let exponential = base * pow(2, Double(attempt - 1))
        let capped = min(exponential, cap)
        // Jitter penuh: jeda acak antara 0 dan nilai terhitung.
        return capped * (0.5 + 0.5 * max(0, min(1, jitter)))
    }
}
