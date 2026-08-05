import Foundation
import Testing
@testable import ArchiveKit

/// Kasus 4, 5, dan 6 di `test-cases.md`.
@Suite("Decoder toleran dan parser")
struct ParsingTests {

    // MARK: - Kasus 4: parser durasi

    @Test("durasi: detik desimal dan jam:menit:detik", arguments: [
        ("351.4", 351_400),
        ("5:51", 351_000),
        ("1:02:33", 3_753_000),
        ("0", 0),
        ("59:59", 3_599_000)
    ])
    func durationParsesBothFormats(input: String, expected: Int) {
        #expect(IAParse.durationMS(input) == expected)
    }

    @Test("durasi: masukan tidak valid menghasilkan nil", arguments: [
        "", "abc", "  ", "1:2:3:4", "-5", "1:ab"
    ])
    func durationRejectsInvalid(input: String) {
        #expect(IAParse.durationMS(input) == nil)
    }

    @Test("durasi: field tidak ada menghasilkan nil")
    func durationHandlesMissingField() {
        #expect(IAParse.durationMS(nil) == nil)

        // Lewat IAValue, sebagaimana dipakai di produksi.
        let file = try! makeFiles(#"[{"name":"a.mp3"}]"#)[0]
        #expect(file.length?.durationMS == nil)
    }

    // MARK: - Kasus 5: parser nomor track

    @Test("nomor track: bentuk polos, nomor/total, dan sisi piringan", arguments: [
        ("1", 1),
        ("1/3", 1),
        ("12/24", 12),
        ("A1", 1),
        ("B2", 2),
        ("07", 7)
    ])
    func trackNumberParses(input: String, expected: Int) {
        #expect(IAParse.trackNumber(input) == expected)
    }

    @Test("nomor track: masukan kosong menghasilkan nil", arguments: ["", "A", "/", "-"])
    func trackNumberRejectsInvalid(input: String) {
        #expect(IAParse.trackNumber(input) == nil)
    }

    // MARK: - Kasus 6: decoding tipe yang tidak konsisten

    @Test("creator boleh String, array, atau null")
    func creatorAcceptsEveryShape() throws {
        struct Wrapper: Decodable { let creator: IAValue? }

        func decode(_ json: String) throws -> IAValue? {
            try JSONDecoder().decode(Wrapper.self, from: Data(json.utf8)).creator
        }

        #expect(try decode(#"{"creator": "Satu Nama"}"#)?.values == ["Satu Nama"])
        #expect(try decode(#"{"creator": ["Nama A", "Nama B"]}"#)?.values == ["Nama A", "Nama B"])

        // Untuk properti opsional, JSON null dan field yang tidak ada sama-sama
        // menghasilkan nil — Decodable memakai decodeIfPresent, jadi
        // IAValue.init(from:) tidak pernah dipanggil. Yang penting: tidak melempar.
        #expect(try decode(#"{"creator": null}"#) == nil)
        #expect(try decode(#"{}"#) == nil)

        // Kalau field-nya wajib, barulah jalur decodeNil() milik IAValue yang
        // menangani null.
        struct Wajib: Decodable { let creator: IAValue }
        let nonOptional = try JSONDecoder().decode(Wajib.self, from: Data(#"{"creator": null}"#.utf8))
        #expect(nonOptional.creator.values == [])

        // Beberapa nama digabung untuk ditampilkan.
        #expect(try decode(#"{"creator": ["Nama A", "Nama B"]}"#)?.joined() == "Nama A, Nama B")
    }

    @Test("year boleh Int, String, atau tanggal penuh")
    func yearAcceptsEveryShape() throws {
        struct Wrapper: Decodable { let year: IAValue? }

        func year(_ json: String) throws -> Int? {
            try JSONDecoder().decode(Wrapper.self, from: Data(json.utf8)).year?.yearValue
        }

        #expect(try year(#"{"year": 1945}"#) == 1945)
        #expect(try year(#"{"year": "1945"}"#) == 1945)
        #expect(try year(#"{"year": "1945-03-12"}"#) == 1945)
        #expect(try year(#"{"year": null}"#) == nil)
        #expect(try year(#"{"year": ""}"#) == nil)
    }

    @Test("angka yang dikirim sebagai string tetap terbaca")
    func numbersArriveAsStrings() throws {
        let files = try makeFiles(#"""
        [{"name": "a.mp3", "size": "8419768", "length": "351.4"}]
        """#)
        #expect(files[0].sizeBytes == 8_419_768)
        #expect(files[0].length?.durationMS == 351_400)
    }

    @Test("bentuk yang tidak dipahami tidak menggagalkan seluruh item")
    func unknownShapesDegradeGracefully() throws {
        struct Wrapper: Decodable { let subject: IAValue? }
        // Objek, bukan String maupun array — tidak boleh melempar.
        let decoded = try JSONDecoder().decode(
            Wrapper.self,
            from: Data(#"{"subject": {"aneh": true}}"#.utf8)
        )
        #expect(decoded.subject?.isEmpty == true)
    }

    // MARK: - Judul cadangan

    @Test("judul cadangan dirapikan dari nama berkas")
    func titleFallsBackToCleanedFileName() {
        #expect(IAParse.titleFromFileName("gd77-05-08d1t01.flac") == "gd77 05 08d1t01")
        #expect(IAParse.titleFromFileName("lagu_bagus.mp3") == "lagu bagus")
    }
}
