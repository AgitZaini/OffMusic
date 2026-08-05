import Foundation
import AVFoundation
import CryptoKit

/// Menyimpan sampul album sebagai **berkas di disk**, bukan BLOB di SQLite.
///
/// Menyimpan gambar di database membengkakkan berkasnya dan memperlambat setiap
/// query yang menyentuh tabel album. Kolom `albums.artwork_path` menunjuk ke
/// cache ini, dan `albums.artwork_hash` dipakai mendeteksi sampul yang berubah.
public struct ArtworkCache: Sendable {

    private let directory: URL

    /// `FileManager` tidak Sendable, jadi tidak disimpan sebagai properti.
    /// `FileManager.default` sendiri aman dipakai lintas thread.
    private var fileManager: FileManager { .default }

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Caches/OffMusic/Artwork`.
    public static func defaultDirectory(fileManager: FileManager = .default) throws -> URL {
        let caches = try fileManager.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return caches
            .appendingPathComponent("OffMusic", isDirectory: true)
            .appendingPathComponent("Artwork", isDirectory: true)
    }

    /// Nama berkas sampul di folder album, diperiksa berurutan.
    static let folderCoverNames = [
        "cover.jpg", "cover.jpeg", "cover.png",
        "folder.jpg", "folder.jpeg", "folder.png",
        "front.jpg", "album.jpg"
    ]

    public struct Result: Sendable, Equatable {
        public let path: String
        public let hash: String
    }

    /// Sampul bisa tertanam di berkas audio **atau** berupa `cover.jpg` di
    /// folder yang sama. Keduanya diperiksa; yang tertanam menang karena lebih
    /// spesifik untuk berkas itu.
    ///
    /// Hasilnya di-cache ke disk supaya tidak perlu diekstrak ulang setiap
    /// render — mengekstrak sampul dari 50 berkas setiap kali grid album
    /// digulir akan membuat UI tersendat.
    public func artwork(forFileAt url: URL) async -> Result? {
        if let embedded = await Self.embeddedArtwork(at: url) {
            return store(embedded)
        }
        if let fromFolder = folderArtwork(near: url) {
            return store(fromFolder)
        }
        return nil
    }

    static func embeddedArtwork(at url: URL) async -> Data? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return nil }

        for item in items {
            // Kunci umum `artwork` mencakup APIC (ID3), covr (M4A), dan
            // METADATA_BLOCK_PICTURE (Vorbis).
            guard item.commonKey == .commonKeyArtwork
                    || (item.key as? String)?.uppercased().contains("PICTURE") == true
                    || (item.key as? String) == "covr"
            else { continue }

            if let data = try? await item.load(.dataValue), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    func folderArtwork(near url: URL) -> Data? {
        let folder = url.deletingLastPathComponent()
        for name in Self.folderCoverNames {
            let candidate = folder.appendingPathComponent(name)
            if let data = try? Data(contentsOf: candidate), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    /// Nama berkas cache diambil dari hash isinya, jadi dua album dengan sampul
    /// identik otomatis berbagi satu berkas.
    func store(_ data: Data) -> Result? {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let destination = directory.appendingPathComponent("\(hash).\(Self.fileExtension(for: data))")

        if fileManager.fileExists(atPath: destination.path) {
            return Result(path: destination.path, hash: hash)
        }

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            // Tulis ke .partial lalu rename, sama seperti unduhan: berkas
            // setengah jadi tidak boleh terlihat oleh pembaca lain.
            let temporary = destination.appendingPathExtension("partial")
            try data.write(to: temporary, options: .atomic)
            if fileManager.fileExists(atPath: destination.path) {
                try? fileManager.removeItem(at: temporary)
            } else {
                try fileManager.moveItem(at: temporary, to: destination)
            }
        } catch {
            return nil
        }
        return Result(path: destination.path, hash: hash)
    }

    static func fileExtension(for data: Data) -> String {
        // Angka ajaib PNG: 89 50 4E 47.
        if data.count >= 4, data[0] == 0x89, data[1] == 0x50, data[2] == 0x4E, data[3] == 0x47 {
            return "png"
        }
        return "jpg"
    }
}
