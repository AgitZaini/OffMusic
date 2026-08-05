import Foundation
import AVFoundation

/// Membaca tag dan properti format dari satu berkas audio.
///
/// `AVAsset` mengembalikan **nama kunci mentah**, bukan kunci umum yang seragam:
/// MP3 memberi `TIT2`, FLAC memberi `TITLE`, M4A memberi `©nam`. Karena itu
/// pemetaannya ditulis eksplisit di bawah, bukan mengandalkan `commonMetadata`
/// yang tidak memuat nomor track, nomor disc, maupun album artist.
public struct MetadataReader: Sendable {

    public init() {}

    /// Ekstensi yang dipindai. Sengaja lebih sempit daripada yang bisa dibaca
    /// `AVAsset` — berkas video kebetulan juga punya trek audio, dan tidak ada
    /// gunanya masuk perpustakaan musik.
    public static let audioExtensions: Set<String> = [
        "mp3", "flac", "m4a", "aac", "ogg", "oga", "opus",
        "wav", "wave", "aif", "aiff", "aifc", "alac"
    ]

    public static func isAudioFile(_ url: URL) -> Bool {
        audioExtensions.contains(url.pathExtension.lowercased())
    }

    // MARK: - Pemetaan kunci

    /// Kunci mentah per format, dinormalkan ke satu bidang domain.
    /// Urutannya penting: yang di depan menang.
    private static let keyMap: [Field: [String]] = [
        .title:       ["TIT2", "TITLE", "©nam", "TT2"],
        .artist:      ["TPE1", "ARTIST", "©ART", "TP1"],
        .album:       ["TALB", "ALBUM", "©alb", "TAL"],
        .albumArtist: ["TPE2", "ALBUMARTIST", "ALBUM ARTIST", "aART", "TP2"],
        .track:       ["TRCK", "TRACKNUMBER", "trkn", "TRK"],
        .disc:        ["TPOS", "DISCNUMBER", "disk", "TPA"],
        .genre:       ["TCON", "GENRE", "©gen", "TCO"],
        .year:        ["TDRC", "TYER", "DATE", "©day", "TYE", "TDRL"],
        .compilation: ["TCMP", "COMPILATION", "cpil"]
    ]

    enum Field: Hashable, CaseIterable {
        case title, artist, album, albumArtist, track, disc, genre, year, compilation
    }

    // MARK: - Membaca

    /// Menghasilkan draft siap disimpan. Melempar `LibraryError.fileMissing`
    /// kalau berkasnya tidak ada.
    ///
    /// Berkas audio rusak itu normal, bukan kasus luar biasa — kalau `AVAsset`
    /// gagal membaca tag, draft tetap dikembalikan dengan judul dari nama
    /// berkas, supaya satu berkas rusak tidak menggagalkan seluruh pemindaian.
    public func read(fileAt url: URL, fileManager: FileManager = .default) async throws -> TrackDraft {
        guard fileManager.fileExists(atPath: url.path) else {
            throw LibraryError.fileMissing(path: url.path)
        }

        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.int64Value
        let mtime = attributes?[.modificationDate] as? Date

        var draft = TrackDraft(
            title: url.deletingPathExtension().lastPathComponent,
            filePath: url.path,
            fileSize: fileSize,
            fileMTime: mtime,
            contentHash: ContentHash.ofFirstMegabyte(at: url)
        )

        let asset = AVURLAsset(url: url)
        var values: [Field: String] = [:]

        // Berkas rusak: pertahankan judul dari nama berkas dan lanjut.
        if let items = try? await asset.load(.metadata) {
            values = await Self.extract(from: items)
        }

        if let title = values[.title], !title.isEmpty { draft.title = title }
        draft.artistName = values[.artist]
        draft.albumTitle = values[.album]
        draft.albumArtistName = values[.albumArtist]
        draft.trackNo = TagParse.number(values[.track])
        draft.discNo = TagParse.number(values[.disc])
        draft.genre = values[.genre]
        draft.year = TagParse.year(values[.year])
        draft.isCompilation = TagParse.flag(values[.compilation])

        if let duration = try? await asset.load(.duration), duration.isNumeric {
            draft.durationMS = Int((CMTimeGetSeconds(duration) * 1000).rounded())
        }

        if let track = try? await asset.loadTracks(withMediaType: .audio).first {
            await Self.applyFormat(from: track, to: &draft, fileSize: fileSize)
        }

        return draft
    }

    /// Kunci mentah diambil dari `item.key`; sebagian format menaruhnya di
    /// `identifier` dengan awalan ruang-nama.
    ///
    /// Nilainya dimuat lewat `load(.stringValue)`, bukan properti `stringValue`
    /// yang sudah usang sejak macOS 13 — dan beberapa format menyimpan angka
    /// bukan sebagai String, misalnya `trkn` di M4A yang berupa data biner.
    private static func extract(from items: [AVMetadataItem]) async -> [Field: String] {
        var result: [Field: String] = [:]
        for (field, keys) in keyMap {
            for key in keys {
                guard let item = items.first(where: { matches($0, key: key) }) else { continue }

                if let value = try? await item.load(.stringValue),
                   !value.trimmingCharacters(in: .whitespaces).isEmpty {
                    result[field] = value
                    break
                }
                if let number = try? await item.load(.numberValue) {
                    result[field] = number.stringValue
                    break
                }
            }
        }
        return result
    }

    private static func matches(_ item: AVMetadataItem, key: String) -> Bool {
        if let itemKey = item.key as? String,
           itemKey.caseInsensitiveCompare(key) == .orderedSame {
            return true
        }
        // Identifier berbentuk "org.id3.TIT2" atau "org.xiph.TITLE".
        if let identifier = item.identifier?.rawValue,
           let last = identifier.split(separator: "/").last ?? identifier.split(separator: ".").last,
           last.caseInsensitiveCompare(key) == .orderedSame {
            return true
        }
        return false
    }

    private static func applyFormat(
        from track: AVAssetTrack,
        to draft: inout TrackDraft,
        fileSize: Int64?
    ) async {
        guard let descriptions = try? await track.load(.formatDescriptions),
              let description = descriptions.first else { return }

        let subtype = CMFormatDescriptionGetMediaSubType(description)
        draft.codec = Self.codecName(subtype)

        if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
            draft.sampleRate = Int(asbd.mSampleRate)
            draft.channels = Int(asbd.mChannelsPerFrame)
        }

        if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
            draft.bitrate = Int(rate)
        } else if let fileSize, draft.durationMS > 0 {
            // FLAC tidak melaporkan estimatedDataRate — hitung dari ukuran
            // berkas dibagi durasi.
            draft.bitrate = Int(Double(fileSize) * 8 / (Double(draft.durationMS) / 1000))
        }
    }

    /// FourCC menjadi nama codec seperti yang dipakai kolom `tracks.codec`.
    static func codecName(_ subtype: FourCharCode) -> String {
        let raw = withUnsafeBytes(of: subtype.bigEndian) {
            String(bytes: $0, encoding: .ascii) ?? ""
        }.trimmingCharacters(in: CharacterSet(charactersIn: ". \0"))

        switch raw.lowercased() {
        case "mp3", "mp4a": return raw.lowercased() == "mp3" ? "mp3" : "aac"
        case "flac":        return "flac"
        case "alac":        return "alac"
        case "opus":        return "opus"
        case "lpcm":        return "pcm"
        default:            return raw.lowercased()
        }
    }
}

// MARK: - Parser tag

/// Sengaja tidak memakai `IAParse` milik ArchiveKit: `LibraryKit` hanya boleh
/// bergantung pada GRDB, dan aturan ketergantungan searah lebih berharga
/// daripada menghindari belasan baris yang mirip.
enum TagParse {

    /// `"1"`, `"1/3"`, `"A1"`, atau `"01"` menjadi `1`.
    static func number(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let head = raw.split(separator: "/", maxSplits: 1).first.map(String.init) ?? raw
        let digits = head.filter(\.isNumber)
        guard !digits.isEmpty, let value = Int(digits), value > 0 else { return nil }
        return value
    }

    /// Tahun bisa `"1977"` atau tanggal penuh `"1977-05-08"`.
    static func year(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        var digits = ""
        for character in raw where character.isNumber {
            digits.append(character)
            if digits.count == 4 { break }
        }
        guard digits.count == 4, let value = Int(digits), value > 1000 else { return nil }
        return value
    }

    static func flag(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return ["1", "true", "yes"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
