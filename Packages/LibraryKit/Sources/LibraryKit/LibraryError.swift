import Foundation

/// Pesan dalam bahasa Indonesia karena tampil langsung ke pengguna.
public enum LibraryError: LocalizedError, Equatable {
    case cannotOpenDatabase(path: String, reason: String)
    case migrationFailed(reason: String)

    /// Track dikenal, tapi audionya belum ada di disk (`file_path IS NULL`).
    /// Setiap jalur pemutaran wajib memeriksa ini sebelum mencoba memutar.
    case trackNotDownloaded(title: String)

    /// Baris track ada di database, tapi berkasnya sudah tidak ada di disk —
    /// biasanya karena dipindahkan atau dihapus di luar aplikasi.
    case fileMissing(path: String)

    case trackNotFound(id: Int64)
    case playlistNotFound(id: Int64)

    public var errorDescription: String? {
        switch self {
        case .cannotOpenDatabase(let path, let reason):
            return "Tidak bisa membuka perpustakaan di \(path): \(reason)"
        case .migrationFailed(let reason):
            return "Pembaruan struktur database gagal: \(reason)"
        case .trackNotDownloaded(let title):
            return "“\(title)” belum diunduh, jadi belum bisa diputar."
        case .fileMissing(let path):
            return "Berkas audio tidak ditemukan di \(path)."
        case .trackNotFound(let id):
            return "Track dengan id \(id) tidak ada di perpustakaan."
        case .playlistNotFound(let id):
            return "Playlist dengan id \(id) tidak ada."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .trackNotDownloaded:
            return "Unduh dulu track ini dari halaman detailnya."
        case .fileMissing:
            return "Jalankan pemindaian ulang perpustakaan."
        case .cannotOpenDatabase, .migrationFailed, .trackNotFound, .playlistNotFound:
            return nil
        }
    }
}
