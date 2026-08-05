import Foundation

/// Pesan dalam bahasa Indonesia karena tampil langsung ke pengguna.
public enum DownloadError: LocalizedError, Equatable {
    case invalidURL(fileName: String)
    case network(reason: String)
    case httpStatus(code: Int)
    case rateLimited(retryAfter: TimeInterval?)
    case checksumMismatch(expected: String, actual: String)
    /// Server menolak melanjutkan unduhan; berkas separuhnya dibuang dan
    /// percobaan berikutnya mulai dari awal.
    case resumeRejected
    case destinationNotWritable(path: String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let fileName):
            return "Alamat unduhan untuk “\(fileName)” tidak valid."
        case .network(let reason):
            return "Unduhan terputus: \(reason)"
        case .httpStatus(let code):
            return "Server membalas dengan status \(code)."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Terlalu banyak permintaan. Menunggu \(Int(retryAfter)) detik sebelum mencoba lagi."
            }
            return "Terlalu banyak permintaan ke Internet Archive."
        case .checksumMismatch:
            return "Berkas hasil unduhan rusak dan sudah dibuang."
        case .resumeRejected:
            return "Berkas di server berubah, unduhan dimulai ulang dari awal."
        case .destinationNotWritable(let path):
            return "Tidak bisa menulis ke \(path)."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .checksumMismatch, .resumeRejected, .network, .httpStatus:
            return "Unduhan akan dicoba lagi otomatis."
        case .rateLimited:
            return "Antrian akan melanjutkan sendiri setelah jeda."
        case .invalidURL, .destinationNotWritable:
            return nil
        }
    }

    /// Kesalahan yang tidak akan membaik dengan mencoba ulang.
    public var isPermanent: Bool {
        switch self {
        case .invalidURL, .destinationNotWritable:
            return true
        case .httpStatus(let code):
            // 4xx selain 408 dan 429 berarti permintaannya sendiri yang salah.
            return (400..<500).contains(code) && code != 408 && code != 429
        case .network, .rateLimited, .checksumMismatch, .resumeRejected:
            return false
        }
    }
}
