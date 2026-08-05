import Foundation
import CryptoKit

/// Hash isi berkas untuk mendeteksi berkas yang **pindah folder**.
///
/// Kolom `tracks.content_hash` menyimpan hash 1 MB pertama, bukan seluruh
/// berkas: kalau pengguna memindahkan 50.000 lagu ke folder lain, scanner harus
/// bisa mengenali bahwa itu track yang sama tanpa membaca ratusan gigabyte.
/// Satu megabyte sudah cukup — tabrakan antar-lagu berbeda praktis tidak terjadi
/// karena header dan awal audio sudah sangat khas.
enum ContentHash {

    static let sampleSize = 1024 * 1024

    static func ofFirstMegabyte(at url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        guard let data = try? handle.read(upToCount: sampleSize), !data.isEmpty else {
            return nil
        }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
