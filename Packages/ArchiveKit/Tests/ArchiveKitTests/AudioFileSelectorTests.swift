import Foundation
import Testing
@testable import ArchiveKit

/// Kasus 1, 2, 3, 9, dan 10 di `test-cases.md`.
///
/// Jalankan semuanya setiap kali `AudioFileSelector` diubah. Kasus 3 adalah uji
/// regresi untuk bug yang pernah lolos — jangan dihapus.
@Suite("Pemilihan berkas audio")
struct AudioFileSelectorTests {

    // MARK: - Kasus 1: menyaring berkas non-audio

    @Test("hanya berkas audio yang lolos saringan")
    func filtersOutNonAudio() throws {
        let files = try makeFiles(#"""
        [
          {"name": "lagu.mp3",              "source": "original",   "format": "VBR MP3"},
          {"name": "lagu.flac",             "source": "derivative", "format": "Flac"},
          {"name": "lagu_spectrogram.png",  "source": "derivative", "format": "Spectrogram"},
          {"name": "item_files.xml",        "source": "original",   "format": "Metadata"},
          {"name": "__ia_thumb.jpg",        "source": "original",   "format": "Item Tile"},
          {"name": "item_archive.torrent",  "source": "original",   "format": "Archive BitTorrent"},
          {"name": "lagu.afpk",             "source": "derivative", "format": "Unknown"},
          {"name": "sample.mp3",            "source": "derivative", "format": "VBR MP3"}
        ]
        """#)

        let lolos = AudioFileSelector.filter(files).map(\.name)
        #expect(lolos == ["lagu.mp3", "lagu.flac"])
    }

    /// `sample.mp3` ekstensinya audio, tapi itu pratinjau 30 detik buatan
    /// Internet Archive — bukan lagu utuh.
    @Test("sample.mp3 dibuang meski ekstensinya audio")
    func dropsInternetArchivePreview() throws {
        let files = try makeFiles(#"[{"name": "sample.mp3", "format": "VBR MP3"}]"#)
        #expect(AudioFileSelector.filter(files).isEmpty)
    }

    @Test("format tak dikenal tetap lolos kalau ekstensinya audio")
    func unknownFormatDefersToExtension() throws {
        // Daftar `format` dari Internet Archive tidak lengkap, jadi ekstensi
        // yang jadi penentu akhir.
        let files = try makeFiles(#"[{"name": "lagu.opus", "format": "Format Baru Yang Belum Ada"}]"#)
        #expect(AudioFileSelector.filter(files).map(\.name) == ["lagu.opus"])
    }

    // MARK: - Kasus 2: mengelompokkan varian jadi satu track

    /// Tiga berkas, satu track logis — dan varian terpilih bergantung preferensi.
    private static let tigaVarian = #"""
    [
      {"name": "lagu.flac",     "source": "original",   "format": "Flac",    "size": "31000000",
       "title": "Bertha", "track": "1", "album": "Cornell 77"},
      {"name": "lagu.mp3",      "source": "derivative", "original": "lagu.flac", "format": "VBR MP3",     "size": "8400000"},
      {"name": "lagu_64kb.mp3", "source": "derivative", "original": "lagu.flac", "format": "64Kbps MP3",  "size": "2800000"}
    ]
    """#

    @Test("tiga varian menjadi satu track, bukan tiga")
    func groupsVariantsIntoOneTrack() throws {
        let files = try makeFiles(Self.tigaVarian)
        let groups = AudioFileSelector.group(AudioFileSelector.filter(files))
        #expect(groups.count == 1)
        #expect(groups[0].count == 3)
    }

    @Test("varian terpilih mengikuti preferensi kualitas", arguments: [
        (QualityPreference.lossless, "lagu.flac"),
        (QualityPreference.balanced, "lagu.mp3"),
        (QualityPreference.smallest, "lagu_64kb.mp3")
    ])
    func picksVariantByQuality(quality: QualityPreference, expected: String) throws {
        let files = try makeFiles(Self.tigaVarian)
        let resolved = AudioFileSelector.resolve(files: files, quality: quality)
        #expect(resolved.count == 1)
        #expect(resolved[0].fileName == expected)
    }

    @Test("sufiks bitrate tidak memecah grup meski field original kosong")
    func groupsByStrippedBitrateSuffix() throws {
        let files = try makeFiles(#"""
        [
          {"name": "lagu.mp3",       "source": "original",   "format": "VBR MP3",    "size": "8400000"},
          {"name": "lagu_64kb.mp3",  "source": "derivative", "format": "64Kbps MP3", "size": "2800000"}
        ]
        """#)
        let groups = AudioFileSelector.group(AudioFileSelector.filter(files))
        #expect(groups.count == 1)
    }

    // MARK: - Kasus 3: REGRESI — metadata bertahan saat memilih derivative

    /// Bug ini pernah lolos ke tahap berikutnya. Gejalanya tidak kentara:
    /// aplikasi tetap jalan, unduhan tetap berhasil, tapi urutan album jadi acak.
    ///
    /// Kalau uji ini gagal, gejalanya: `trackNo` bernilai nil, judul jatuh ke
    /// nama berkas, dan seluruh album terurut alfabetis alih-alih berdasarkan
    /// nomor track.
    @Test("metadata dari berkas original bertahan saat derivative yang dipilih")
    func metadataSurvivesDerivativeSelection() throws {
        let files = try makeFiles(#"""
        [
          {"name": "lagu.flac", "source": "original", "format": "Flac", "size": "31000000",
           "title": "Bertha", "track": "1", "album": "Cornell 77"},
          {"name": "lagu.mp3",  "source": "derivative", "original": "lagu.flac",
           "format": "VBR MP3", "size": "8400000"}
        ]
        """#)

        let resolved = AudioFileSelector.resolve(files: files, quality: .balanced)
        #expect(resolved.count == 1)

        let track = try #require(resolved.first)
        // Berkas yang diunduh berasal dari varian terpilih...
        #expect(track.fileName == "lagu.mp3")
        // ...tapi metadatanya berasal dari donor `original`.
        #expect(track.title == "Bertha")
        #expect(track.trackNo == 1)
        #expect(track.album == "Cornell 77")
    }

    @Test("penggabungan juga jalan pada bentuk nyata di api-shapes.md")
    func mergeWorksOnRealResponseShape() throws {
        // Di item nyata ini justru MP3 yang original dan FLAC yang derivative.
        let envelope = try JSONDecoder().decode(
            IAMetadataEnvelope.self,
            from: Fixture.data("metadata-ibert")
        )
        let resolved = AudioFileSelector.resolve(files: envelope.files ?? [], quality: .lossless)

        #expect(resolved.count == 1)
        let track = try #require(resolved.first)
        #expect(track.fileName == "01.I.Palermo.flac")   // lossless dipilih
        #expect(track.title == "01. I. Palermo")          // metadata dari MP3 original
        #expect(track.trackNo == 1)                       // "1/3" → 1
        #expect(track.album == "IBERT: Escales")
        #expect(track.durationMS == 351_400)
    }

    // MARK: - Kasus 9: item tanpa metadata sama sekali

    @Test("tanpa metadata, judul jatuh ke nama berkas dan urutannya natural")
    func fallsBackToFileNameWithNaturalOrder() throws {
        let files = try makeFiles(#"""
        [
          {"name": "gd77-05-08d1t10.flac", "source": "original", "format": "Flac", "size": "10"},
          {"name": "gd77-05-08d1t02.flac", "source": "original", "format": "Flac", "size": "10"},
          {"name": "gd77-05-08d1t01.flac", "source": "original", "format": "Flac", "size": "10"}
        ]
        """#)

        let resolved = AudioFileSelector.resolve(files: files, quality: .lossless)
        #expect(resolved.count == 3)

        // Judul dirapikan dari nama berkas.
        #expect(resolved[0].title == nil)
        #expect(IAParse.titleFromFileName(resolved[0].fileName) == "gd77 05 08d1t01")

        // track2 sebelum track10, bukan urutan alfabetis.
        #expect(resolved.map(\.fileName) == [
            "gd77-05-08d1t01.flac",
            "gd77-05-08d1t02.flac",
            "gd77-05-08d1t10.flac"
        ])
    }

    // MARK: - Kasus 10: urutan multi-disc

    @Test("terurut disc dulu, lalu nomor track; tanpa nomor di akhir")
    func sortsByDiscThenTrackWithUnnumberedLast() throws {
        let files = try makeFiles(#"""
        [
          {"name": "e.flac", "source": "original", "format": "Flac", "size": "10", "title": "tanpa nomor"},
          {"name": "d.flac", "source": "original", "format": "Flac", "size": "10", "disc": "2", "track": "2", "title": "d"},
          {"name": "b.flac", "source": "original", "format": "Flac", "size": "10", "disc": "1", "track": "2", "title": "b"},
          {"name": "c.flac", "source": "original", "format": "Flac", "size": "10", "disc": "2", "track": "1", "title": "c"},
          {"name": "a.flac", "source": "original", "format": "Flac", "size": "10", "disc": "1", "track": "1", "title": "a"}
        ]
        """#)

        let resolved = AudioFileSelector.resolve(files: files, quality: .lossless)
        // Track tanpa nomor di akhir seluruh daftar — bukan menyelip di antara
        // disc 1 dan disc 2.
        #expect(resolved.map(\.title) == ["a", "b", "c", "d", "tanpa nomor"])
    }

    @Test("track tanpa nomor ditempatkan di akhir, bukan di awal")
    func unnumberedTracksGoLast() throws {
        let files = try makeFiles(#"""
        [
          {"name": "z.flac", "source": "original", "format": "Flac", "size": "10", "title": "tanpa nomor"},
          {"name": "a.flac", "source": "original", "format": "Flac", "size": "10", "track": "1", "title": "satu"},
          {"name": "b.flac", "source": "original", "format": "Flac", "size": "10", "track": "2", "title": "dua"}
        ]
        """#)

        let resolved = AudioFileSelector.resolve(files: files, quality: .lossless)
        #expect(resolved.map(\.title) == ["satu", "dua", "tanpa nomor"])
    }
}
