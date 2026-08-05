import Foundation
import Testing
@testable import LibraryKit

/// Berkas uji sungguhan, bukan mock: yang diuji di sini justru perilaku
/// AVFoundation dalam membaca ID3v2 dan Vorbis comments.
enum AudioFixture {
    static func url(_ name: String) throws -> URL {
        let parts = name.split(separator: ".")
        guard let url = Bundle.module.url(
            forResource: String(parts[0]),
            withExtension: String(parts[1]),
            subdirectory: "Fixtures"
        ) else {
            throw Failure.missing(name)
        }
        return url
    }

    enum Failure: Error, CustomStringConvertible {
        case missing(String)
        var description: String {
            switch self { case .missing(let n): return "fixture \(n) tidak ditemukan" }
        }
    }
}

@Suite("Pembacaan metadata")
struct MetadataReaderTests {

    private let reader = MetadataReader()

    /// Inti keputusan Fase 3: `CLAUDE.md` semula menyebut AVFoundation lemah
    /// untuk FLAC dan mensyaratkan bridge C++ ke TagLib. Uji ini yang menahan
    /// klaim sebaliknya — kalau suatu saat gagal, TagLib memang dibutuhkan.
    @Test("Vorbis comments FLAC terbaca lengkap tanpa TagLib")
    func readsFLACVorbisComments() async throws {
        let draft = try await reader.read(fileAt: try AudioFixture.url("bertag.flac"))

        #expect(draft.title == "Bertha")
        #expect(draft.artistName == "Grateful Dead")
        #expect(draft.albumTitle == "Cornell 77")
        #expect(draft.albumArtistName == "Grateful Dead")
        #expect(draft.trackNo == 1)
        #expect(draft.discNo == 2)
        #expect(draft.year == 1977)
        #expect(draft.genre == "rock")
        #expect(draft.codec == "flac")
    }

    @Test("ID3v2 MP3 terbaca, termasuk album artist dan track bentuk nomor/total")
    func readsMP3ID3Tags() async throws {
        let draft = try await reader.read(fileAt: try AudioFixture.url("bertag.mp3"))

        #expect(draft.title == "I. Palermo")
        #expect(draft.albumTitle == "IBERT: Escales")
        #expect(draft.genre == "classical")
        #expect(draft.year == 1945)
        // TRCK berbentuk "1/3", sama seperti field `track` di Internet Archive.
        #expect(draft.trackNo == 1)
        // TPE2 adalah album artist — inilah yang dipakai mengelompokkan album.
        #expect(draft.albumArtistName == "Artur Rodzinski, New York Philharmonic Orchestra")
        #expect(draft.codec == "mp3")
    }

    @Test("properti format terisi untuk kolom tracks")
    func readsFormatProperties() async throws {
        let mp3 = try await reader.read(fileAt: try AudioFixture.url("bertag.mp3"))
        #expect(mp3.sampleRate == 44100)
        #expect(mp3.channels == 2)
        #expect((mp3.bitrate ?? 0) > 0)

        // FLAC tidak melaporkan estimatedDataRate, jadi bitrate-nya dihitung
        // dari ukuran berkas dibagi durasi.
        let flac = try await reader.read(fileAt: try AudioFixture.url("bertag.flac"))
        #expect(flac.sampleRate == 44100)
        #expect((flac.bitrate ?? 0) > 0, "bitrate FLAC tidak dihitung dari ukuran berkas")
    }

    @Test("berkas tanpa tag jatuh ke nama berkas sebagai judul")
    func fallsBackToFileName() async throws {
        let draft = try await reader.read(fileAt: try AudioFixture.url("tanpatag.m4a"))
        #expect(draft.title == "tanpatag")
        #expect(draft.artistName == nil)
    }

    /// Berkas audio rusak itu normal, bukan kasus luar biasa.
    @Test("berkas rusak tidak melempar, judulnya jatuh ke nama berkas", arguments: [
        "rusak.flac", "rusak.mp3"
    ])
    func corruptFilesDegradeGracefully(name: String) async throws {
        let draft = try await reader.read(fileAt: try AudioFixture.url(name))
        let expected = (name as NSString).deletingPathExtension
        #expect(draft.title == expected)
        #expect(draft.filePath != nil)
    }

    @Test("berkas yang tidak ada melempar fileMissing")
    func missingFileThrows() async {
        await #expect(throws: LibraryError.fileMissing(path: "/tidak/ada.flac")) {
            try await MetadataReader().read(fileAt: URL(fileURLWithPath: "/tidak/ada.flac"))
        }
    }

    @Test("ukuran, mtime, dan content hash terisi")
    func capturesFileAttributes() async throws {
        let draft = try await reader.read(fileAt: try AudioFixture.url("bertag.flac"))
        #expect((draft.fileSize ?? 0) > 0)
        #expect(draft.fileMTime != nil)
        #expect(draft.contentHash?.count == 64, "SHA256 heksadesimal panjangnya 64 karakter")
    }

    @Test("ekstensi audio dikenali, yang lain ditolak", arguments: [
        ("lagu.flac", true), ("lagu.mp3", true), ("lagu.M4A", true), ("lagu.opus", true),
        ("lagu.mp4", false), ("cover.jpg", false), ("catatan.txt", false), ("lagu", false)
    ])
    func recognisesAudioExtensions(name: String, expected: Bool) {
        #expect(MetadataReader.isAudioFile(URL(fileURLWithPath: "/x/\(name)")) == expected)
    }
}

@Suite("Parser tag")
struct TagParseTests {

    @Test("nomor track", arguments: [
        ("1", 1), ("1/3", 1), ("12/24", 12), ("01", 1), ("A1", 1)
    ])
    func parsesTrackNumbers(input: String, expected: Int) {
        #expect(TagParse.number(input) == expected)
    }

    @Test("nomor tidak valid", arguments: ["", "0", "abc", "0/12"])
    func rejectsInvalidNumbers(input: String) {
        #expect(TagParse.number(input) == nil)
    }

    @Test("tahun", arguments: [("1977", 1977), ("1977-05-08", 1977), ("1945", 1945)])
    func parsesYears(input: String, expected: Int) {
        #expect(TagParse.year(input) == expected)
    }

    @Test("tahun tidak valid", arguments: ["", "77", "abcd", "0500"])
    func rejectsInvalidYears(input: String) {
        #expect(TagParse.year(input) == nil)
    }

    @Test("penanda kompilasi", arguments: [("1", true), ("true", true), ("0", false), ("", false)])
    func parsesCompilationFlag(input: String, expected: Bool) {
        #expect(TagParse.flag(input) == expected)
    }
}
