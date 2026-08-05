import Foundation
import Testing
@testable import ArchiveKit

/// Kasus 7 di `test-cases.md`.
///
/// Atribusi bukan formalitas yang bisa ditunda: kredit yang hilang membuat
/// pemakaian CC-BY tidak sah.
@Suite("Pemetaan lisensi")
struct LicenseTests {

    @Test("licenseurl dipetakan ke kode yang bisa dibaca", arguments: [
        ("http://creativecommons.org/licenses/by/4.0/", "CC-BY-4.0", true),
        ("http://creativecommons.org/licenses/by-nc-sa/3.0/", "CC-BY-NC-SA-3.0", true),
        ("https://creativecommons.org/licenses/by-sa/2.0/", "CC-BY-SA-2.0", true),
        ("http://creativecommons.org/publicdomain/mark/1.0/", "publicdomain", false),
        ("http://creativecommons.org/publicdomain/zero/1.0/", "CC0-1.0", false)
    ])
    func mapsLicenseURL(url: String, code: String, requiresAttribution: Bool) {
        let license = License.parse(url)
        #expect(license.code == code)
        #expect(license.requiresAttribution == requiresAttribution)
        #expect(license.url == url)
    }

    /// Default konservatif, dan disengaja: banyak item lama tidak punya field
    /// lisensi sama sekali, dan menganggapnya bebas pakai itu salah.
    @Test("tanpa licenseurl → unknown, tetap wajib atribusi", arguments: [nil, "", "   "])
    func missingLicenseIsConservative(url: String?) {
        let license = License.parse(url)
        #expect(license.code == "unknown")
        #expect(license.requiresAttribution == true)
    }

    @Test("bentuk URL yang tidak dikenal tidak ditebak-tebak")
    func unknownShapeStaysUnknown() {
        let license = License.parse("https://contoh.test/lisensi-khusus")
        #expect(license.code == "unknown")
        #expect(license.requiresAttribution == true)
    }

    /// Koleksi etree memakai kebijakan izin taper, bukan Creative Commons.
    @Test("item etree tanpa licenseurl ditandai etree-taper")
    func etreeGetsItsOwnCode() {
        let license = InternetArchiveSource.resolveLicense(
            licenseURL: nil,
            collections: ["etree", "GratefulDead"]
        )
        #expect(license.code == "etree-taper")
        #expect(license.requiresAttribution == true)
    }

    @Test("item etree yang punya licenseurl tetap memakai lisensi itu")
    func etreeWithExplicitLicenseKeepsIt() {
        let license = InternetArchiveSource.resolveLicense(
            licenseURL: "http://creativecommons.org/licenses/by/4.0/",
            collections: ["etree"]
        )
        #expect(license.code == "CC-BY-4.0")
    }

    @Test("teks atribusi memuat artis, judul, kode lisensi, dan tautan sumber")
    func attributionCarriesEverythingRequired() {
        let text = InternetArchiveSource.makeAttribution(
            artist: "Artur Rodzinski",
            itemTitle: "IBERT: Escales",
            itemIdentifier: "IbertEscales",
            license: License.parse("http://creativecommons.org/licenses/by-nc-sa/3.0/")
        )
        #expect(text.contains("Artur Rodzinski"))
        #expect(text.contains("IBERT: Escales"))
        #expect(text.contains("CC-BY-NC-SA-3.0"))
        #expect(text.contains("https://archive.org/details/IbertEscales"))
    }
}
