import Foundation

/// Pesan dalam bahasa Indonesia karena tampil langsung ke pengguna.
public enum PlayerError: LocalizedError, Equatable {
    case cannotOpenAudioFile(path: String, reason: String)
    case engineFailed(reason: String)
    case queueEmpty

    public var errorDescription: String? {
        switch self {
        case .cannotOpenAudioFile(let path, let reason):
            return "Berkas audio tidak bisa dibuka (\(path)): \(reason)"
        case .engineFailed(let reason):
            return "Mesin audio gagal dijalankan: \(reason)"
        case .queueEmpty:
            return "Tidak ada lagu di antrian."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .cannotOpenAudioFile:
            return "Berkasnya mungkin rusak. Coba pindai ulang perpustakaan."
        case .engineFailed:
            return "Coba putar ulang, atau jalankan ulang aplikasi."
        case .queueEmpty:
            return nil
        }
    }
}
