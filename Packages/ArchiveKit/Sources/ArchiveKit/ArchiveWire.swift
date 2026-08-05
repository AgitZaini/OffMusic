import Foundation

// Model Codable untuk respons mentah Internet Archive, plus decoder toleran.
//
// Bentuk datanya jauh lebih berantakan daripada API musik biasa: field yang sama
// bisa datang sebagai String tunggal atau array String pada item berbeda, angka
// dikirim sebagai string, dan `length` punya dua format. Decoder yang kaku akan
// gagal pada item pertama yang formatnya berbeda.
//
// Karena itu SETIAP field longgar dibungkus IAValue. Jangan men-decode langsung
// ke String atau Int.

// MARK: - IAValue

/// Menerima String, array String, Int, Double, Bool, atau null, lalu
/// menormalkannya ke `[String]`.
public struct IAValue: Sendable, Equatable, Hashable, Codable {
    public let values: [String]

    public init(_ values: [String]) {
        self.values = values
    }

    public init(_ value: String) {
        self.values = [value]
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            values = []
        } else if let string = try? container.decode(String.self) {
            values = [string]
        } else if let array = try? container.decode([String].self) {
            values = array
        } else if let int = try? container.decode(Int.self) {
            values = [String(int)]
        } else if let double = try? container.decode(Double.self) {
            // Tanpa .0 yang mengganggu kalau nilainya sebenarnya bulat.
            values = [double == double.rounded() && abs(double) < 1e15
                      ? String(Int(double))
                      : String(double)]
        } else if let bool = try? container.decode(Bool.self) {
            values = [bool ? "true" : "false"]
        } else if let mixed = try? container.decode([IAValue].self) {
            // Array campuran, misalnya ["1945", 1946].
            values = mixed.flatMap(\.values)
        } else {
            // Objek atau bentuk lain yang tidak kita pahami. Diamkan, jangan
            // gagalkan seluruh item hanya karena satu field aneh.
            values = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch values.count {
        case 0: try container.encodeNil()
        case 1: try container.encode(values[0])
        default: try container.encode(values)
        }
    }

    public var isEmpty: Bool { values.isEmpty }

    /// Nilai pertama yang tidak kosong.
    public var first: String? {
        values.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Semua nilai digabung, untuk field seperti `creator` yang bisa berisi
    /// beberapa nama.
    public func joined(separator: String = ", ") -> String? {
        let cleaned = values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return cleaned.isEmpty ? nil : cleaned.joined(separator: separator)
    }

    public var intValue: Int? {
        guard let first else { return nil }
        return Int(first) ?? Int(Double(first) ?? .nan)
    }

    public var doubleValue: Double? {
        guard let first else { return nil }
        return Double(first)
    }

    /// Durasi dalam milidetik. Menangani kedua format yang dikirim
    /// Internet Archive — lihat `IAParse.durationMS`.
    public var durationMS: Int? { IAParse.durationMS(first) }

    /// Tahun empat digit. `"1945-03-12"` menghasilkan `1945`.
    public var yearValue: Int? { IAParse.year(first) }

    /// Nomor track. Menangani `"1"`, `"1/3"`, dan `"A1"`.
    public var trackNumber: Int? { IAParse.trackNumber(first) }
}

// MARK: - Parser

public enum IAParse {

    /// `length` datang dalam dua format berbeda:
    ///
    ///   - detik desimal — `"351.4"` pada sebagian besar item
    ///   - jam:menit:detik — `"5:51"`, `"1:02:33"` pada koleksi etree
    ///
    /// Keduanya ditangani di sini supaya tidak ada pemanggil yang perlu tahu.
    public static func durationMS(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2 || parts.count == 3 else { return nil }

            var totalSeconds = 0.0
            for part in parts {
                guard let value = Double(part), value >= 0 else { return nil }
                totalSeconds = totalSeconds * 60 + value
            }
            return Int((totalSeconds * 1000).rounded())
        }

        guard let seconds = Double(text), seconds.isFinite, seconds >= 0 else { return nil }
        // Dibulatkan: 351.4 * 1000 dalam floating point tidak persis 351400.
        return Int((seconds * 1000).rounded())
    }

    /// `track` bisa `"1"`, `"1/3"` (nomor/total), atau `"A1"` (sisi piringan
    /// hitam). Ambil digit dari segmen sebelum garis miring.
    public static func trackNumber(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let head = raw.split(separator: "/", maxSplits: 1).first.map(String.init) ?? raw
        let digits = head.filter(\.isNumber)
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        return value
    }

    /// Tahun bisa Int, String, atau tanggal penuh — ambil empat digit pertama.
    public static func year(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        var digits = ""
        for character in raw where character.isNumber {
            digits.append(character)
            if digits.count == 4 { break }
        }
        guard digits.count == 4, let value = Int(digits) else { return nil }
        return value
    }

    /// Judul cadangan ketika berkas tidak punya metadata sama sekali:
    /// `"gd77-05-08d1t01.flac"` menjadi `"gd77 05 08d1t01"`.
    public static func titleFromFileName(_ fileName: String) -> String {
        let stem = (fileName as NSString).deletingPathExtension
        let spaced = stem
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return spaced.isEmpty ? fileName : spaced
    }
}

// MARK: - Respons pencarian

struct IASearchResponse: Decodable {
    let response: Body

    struct Body: Decodable {
        let numFound: Int
        let start: Int
        let docs: [IADoc]

        enum CodingKeys: String, CodingKey {
            case numFound, start, docs
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            numFound = (try? container.decode(Int.self, forKey: .numFound)) ?? 0
            start = (try? container.decode(Int.self, forKey: .start)) ?? 0
            docs = (try? container.decode([IADoc].self, forKey: .docs)) ?? []
        }
    }
}

/// Satu dokumen hasil pencarian.
///
/// Semua field selain `identifier` wajib opsional: `docs` bisa tidak memuat
/// field yang diminta sama sekali kalau item tidak punya nilainya.
struct IADoc: Decodable {
    let identifier: String
    let title: IAValue?
    let creator: IAValue?
    let collection: IAValue?
    let licenseurl: IAValue?
    let year: IAValue?
    let date: IAValue?
    let downloads: IAValue?
}

// MARK: - Respons metadata

struct IAMetadataEnvelope: Decodable {
    let files: [IAFile]?
    let metadata: IAItemMetadata?
    let filesCount: Int?
    let itemSize: Int?

    enum CodingKeys: String, CodingKey {
        case files, metadata
        case filesCount = "files_count"
        case itemSize = "item_size"
    }

    /// Item yang tidak ada mengembalikan `{}` dengan status **200**, bukan 404.
    /// Inilah satu-satunya cara membedakannya.
    var isEmpty: Bool {
        (files?.isEmpty ?? true) && metadata == nil
    }
}

struct IAItemMetadata: Decodable {
    let identifier: IAValue?
    let mediatype: IAValue?
    let title: IAValue?
    let creator: IAValue?
    let collection: IAValue?
    let licenseurl: IAValue?
    let date: IAValue?
    let year: IAValue?
    let description: IAValue?
    let subject: IAValue?
}

/// Satu berkas di dalam item.
///
/// PENTING: metadata track (`title`, `track`, `album`, `artist`) hanya menempel
/// pada berkas dengan `source == "original"`. Berkas derivative cuma membawa
/// `name`, `format`, `size`, dan `original`. Lihat `AudioFileSelector.merge`.
struct IAFile: Decodable {
    let name: String
    let source: IAValue?
    let original: IAValue?
    let format: IAValue?
    let length: IAValue?
    let size: IAValue?
    let md5: IAValue?

    let title: IAValue?
    let album: IAValue?
    let artist: IAValue?
    let albumArtist: IAValue?
    let track: IAValue?
    let disc: IAValue?
    let genre: IAValue?
    let year: IAValue?

    enum CodingKeys: String, CodingKey {
        case name, source, original, format, length, size, md5
        case title, album, artist, track, disc, genre, year
        case albumArtist = "albumartist"
    }

    var isOriginal: Bool {
        source?.first?.lowercased() == "original"
    }

    var sizeBytes: Int? { size?.intValue }
}
