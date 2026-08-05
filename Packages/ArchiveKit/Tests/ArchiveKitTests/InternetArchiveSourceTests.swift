import Foundation
import Testing
@testable import ArchiveKit

/// Kasus 8 di `test-cases.md`, plus alur ujung-ke-ujung.
/// Semuanya memakai `StubURLProtocol` — tidak ada yang menyentuh jaringan.
///
/// `.serialized` bukan hiasan: `StubURLProtocol` menyimpan handler-nya sebagai
/// state statis (URLProtocol didaftarkan per kelas, bukan per instance), jadi
/// uji yang jalan paralel akan saling menimpa stub satu sama lain.
@Suite("InternetArchiveSource", .serialized)
struct InternetArchiveSourceTests {

    private func makeSource(
        status: Int = 200,
        headers: [String: String] = [:],
        body: @escaping @Sendable () -> Data
    ) -> InternetArchiveSource {
        StubURLProtocol.setHandler { _ in
            StubURLProtocol.Response(statusCode: status, headers: headers, body: body())
        }
        return InternetArchiveSource(session: StubURLProtocol.makeSession())
    }

    // MARK: - Kasus 8: item kosong

    /// Item yang tidak ada mengembalikan `{}` dengan status **200**, bukan 404.
    /// Membedakan "item tidak ada" dari "item ada tapi tanpa audio" penting
    /// untuk pesan kesalahan yang benar.
    @Test("item kosong melempar notFound, bukan daftar track kosong")
    func emptyItemThrowsNotFound() async throws {
        let source = makeSource { try! Fixture.data("metadata-empty") }

        await #expect(throws: MusicSourceError.notFound(identifier: "tidak-ada")) {
            try await source.tracks(forItem: "tidak-ada", quality: .balanced)
        }
    }

    @Test("item yang ada tapi tanpa audio melempar noAudioFiles")
    func itemWithoutAudioIsDistinctFromMissing() async throws {
        let body = Data(#"""
        {
          "files": [{"name": "cover.jpg", "source": "original", "format": "JPEG"}],
          "metadata": {"identifier": "cuma-gambar", "mediatype": "image"}
        }
        """#.utf8)
        let source = makeSource { body }

        await #expect(throws: MusicSourceError.noAudioFiles(identifier: "cuma-gambar")) {
            try await source.tracks(forItem: "cuma-gambar", quality: .balanced)
        }
    }

    // MARK: - Alur metadata ujung-ke-ujung

    @Test("item nyata dipetakan lengkap ke RemoteTrack")
    func mapsRealItemToRemoteTrack() async throws {
        let source = makeSource { try! Fixture.data("metadata-ibert") }
        let tracks = try await source.tracks(forItem: "IbertEscales", quality: .balanced)

        #expect(tracks.count == 1)
        let track = try #require(tracks.first)

        #expect(track.itemIdentifier == "IbertEscales")
        #expect(track.fileName == "01.I.Palermo.mp3")     // balanced → lossy
        #expect(track.title == "01. I. Palermo")
        #expect(track.trackNo == 1)
        #expect(track.album == "IBERT: Escales")
        #expect(track.durationMS == 351_400)
        #expect(track.sizeBytes == 8_419_768)
        #expect(track.md5 == "7c2c00ee00c1e4b2e0f2f51a50fa0259")
        #expect(track.year == 1945)
        #expect(track.genre == "classical")

        // Lisensi dan atribusi wajib ikut, bukan menyusul.
        #expect(track.license.code == "CC-BY-NC-SA-3.0")
        #expect(track.license.requiresAttribution)
        #expect(track.attribution.contains("archive.org/details/IbertEscales"))

        // Album artist diambil dari creator item — inilah yang dipakai
        // LibraryKit untuk mengelompokkan album.
        #expect(track.albumArtist == "Artur Rodzinski, conductor")
    }

    @Test("URL unduhan lewat archive.org/download dan nama berkasnya di-encode")
    func buildsEncodedDownloadURL() {
        let track = RemoteTrack(
            itemIdentifier: "item-abc",
            fileName: "01 Lagu (live), \"versi\".mp3",
            title: "Lagu"
        )
        let url = try! #require(track.downloadURL)

        #expect(url.absoluteString.hasPrefix("https://archive.org/download/item-abc/"))
        #expect(!url.absoluteString.contains(" "))
        // Nama berkas tidak boleh memecah struktur path.
        #expect(url.pathComponents.count == 4)
    }

    // MARK: - Pencarian

    @Test("hasil pencarian ter-decode meski tipe field tidak konsisten")
    func decodesSearchResponse() async throws {
        let source = makeSource { try! Fixture.data("search-response") }
        let results = try await source.search(query: "jazz", page: 1)

        #expect(results.totalFound == 18432)
        #expect(results.items.count == 3)

        // creator String tunggal, collection array.
        let ibert = results.items[0]
        #expect(ibert.creator == "Artur Rodzinski, conductor")
        #expect(ibert.collections == ["78rpm", "audio_music"])
        #expect(ibert.year == 1945)
        #expect(ibert.license.code == "CC-BY-NC-SA-3.0")

        // creator array, collection String tunggal, year Int, downloads String.
        let dead = results.items[1]
        #expect(dead.creator == "Grateful Dead, Betty Cantor-Jackson")
        #expect(dead.collections == ["etree"])
        #expect(dead.year == 1977)
        #expect(dead.downloads == 88012)
        // etree tanpa licenseurl → izin taper, bukan CC.
        #expect(dead.license.code == "etree-taper")

        // Dokumen yang cuma punya identifier tidak boleh menggagalkan decoding.
        let minimal = results.items[2]
        #expect(minimal.identifier == "minimal-item")
        #expect(minimal.title == "minimal-item")
        #expect(minimal.creator == nil)
        #expect(minimal.license.code == "unknown")
    }

    @Test("permintaan pencarian membawa User-Agent dan hanya field yang dipakai")
    func searchRequestIsWellFormed() async throws {
        let source = makeSource { try! Fixture.data("search-response") }
        _ = try await source.search(query: "jazz", page: 2)

        let request = try #require(StubURLProtocol.requests.first)
        let url = try #require(request.url?.absoluteString)

        #expect(request.value(forHTTPHeaderField: "User-Agent")?.contains("OffMusic") == true)
        #expect(url.contains("advancedsearch.php"))
        #expect(url.contains("mediatype:audio") || url.contains("mediatype%3Aaudio"))
        // etree bermediatype "etree", bukan "audio" — tanpa ini seluruh koleksi
        // rekaman konser tidak pernah muncul di hasil pencarian.
        #expect(url.contains("mediatype:etree") || url.contains("mediatype%3Aetree"))
        #expect(url.contains("page=2"))
        #expect(url.contains("fl%5B%5D=identifier"))   // fl[] berulang
        #expect(url.contains("output=json"))
    }

    @Test("batas paginasi terurut 10.000 baris ditandai")
    func flagsSortedPaginationLimit() async throws {
        let source = makeSource { try! Fixture.data("search-response") }

        let awal = try await source.search(query: "jazz", page: 1, rows: 40)
        #expect(!awal.reachedPaginationLimit)

        let dalam = try await source.search(query: "jazz", page: 250, rows: 40)
        #expect(dalam.reachedPaginationLimit)
    }

    @Test("kata kunci kosong ditolak sebelum menyentuh jaringan")
    func rejectsEmptyQuery() async throws {
        let source = makeSource { Data() }
        await #expect(throws: MusicSourceError.invalidQuery(reason: "kata kunci kosong")) {
            try await source.search(query: "   ", page: 1)
        }
        #expect(StubURLProtocol.requests.isEmpty)
    }

    // MARK: - Penanganan kesalahan jaringan

    @Test("status 429 menghasilkan rateLimited beserta Retry-After")
    func honoursRetryAfter() async throws {
        let source = makeSource(status: 429, headers: ["Retry-After": "30"]) { Data() }

        await #expect(throws: MusicSourceError.rateLimited(retryAfter: 30)) {
            try await source.tracks(forItem: "apa-saja", quality: .balanced)
        }
    }

    @Test("status HTTP lain diteruskan apa adanya")
    func propagatesHTTPStatus() async throws {
        let source = makeSource(status: 503) { Data() }

        await #expect(throws: MusicSourceError.httpStatus(code: 503)) {
            try await source.tracks(forItem: "apa-saja", quality: .balanced)
        }
    }

    @Test("JSON rusak menghasilkan error decoding yang bisa dibaca")
    func reportsDecodingFailure() async throws {
        let source = makeSource { Data("bukan json".utf8) }

        await #expect(throws: MusicSourceError.self) {
            try await source.tracks(forItem: "apa-saja", quality: .balanced)
        }
    }

    @Test("pesan kesalahan berbahasa Indonesia karena tampil ke pengguna")
    func errorsAreLocalised() {
        #expect(
            MusicSourceError.notFound(identifier: "abc").errorDescription?
                .contains("tidak ditemukan") == true
        )
        #expect(
            MusicSourceError.rateLimited(retryAfter: 30).errorDescription?
                .contains("30 detik") == true
        )
    }
}

// MARK: - Uji yang benar-benar memanggil archive.org

/// **Mati secara default.** Nyalakan dengan:
///
///     OFFMUSIC_UJI_JARINGAN=1 swift test
///
/// Digerbangi lewat variabel lingkungan, bukan `--skip-tag`, karena SwiftPM
/// belum menyediakan opsi penyaringan berdasarkan tag di baris perintah.
@Suite(
    "InternetArchiveSource — jaringan sungguhan",
    .tags(.jaringan),
    .enabled(if: ProcessInfo.processInfo.environment["OFFMUSIC_UJI_JARINGAN"] == "1")
)
struct InternetArchiveLiveTests {

    @Test("pencarian nyata mengembalikan hasil")
    func liveSearch() async throws {
        let source = InternetArchiveSource()
        let results = try await source.search(query: "collection:netlabels", page: 1)
        #expect(results.totalFound > 0)
        #expect(!results.items.isEmpty)
    }

    @Test("metadata item nyata bisa dipetakan")
    func liveMetadata() async throws {
        let source = InternetArchiveSource()
        let tracks = try await source.tracks(forItem: "IbertEscales", quality: .balanced)
        #expect(!tracks.isEmpty)
        #expect(tracks.allSatisfy { !$0.title.isEmpty })
    }

    @Test("item yang tidak ada tetap melempar notFound")
    func liveMissingItem() async throws {
        let source = InternetArchiveSource()
        await #expect(throws: MusicSourceError.self) {
            try await source.tracks(
                forItem: "item-yang-pasti-tidak-ada-\(UUID().uuidString)",
                quality: .balanced
            )
        }
    }

    /// Sapuan lintas-koleksi. Kualitas metadata di Internet Archive berbeda jauh
    /// antar-koleksi — `netlabels` relatif rapi, `opensource_audio` paling tidak
    /// konsisten — dan decoder toleran baru benar-benar teruji kalau ditembak
    /// beberapa bentuk sekaligus, bukan cuma satu item contoh.
    @Test("beberapa koleksi berbeda ter-decode tanpa error", arguments: [
        "collection:netlabels",
        "collection:etree",
        "collection:78rpm",
        "collection:opensource_audio"
    ])
    func liveSweepAcrossCollections(query: String) async throws {
        let source = InternetArchiveSource()
        let results = try await source.search(query: query, page: 1, rows: 5)
        #expect(!results.items.isEmpty, "\(query) tidak mengembalikan hasil")

        // Ambil satu item per koleksi dan petakan sampai RemoteTrack.
        for item in results.items.prefix(2) {
            do {
                let tracks = try await source.tracks(forItem: item.identifier, quality: .balanced)
                #expect(tracks.allSatisfy { !$0.title.isEmpty }, "judul kosong di \(item.identifier)")
                #expect(tracks.allSatisfy { $0.downloadURL != nil }, "URL unduhan gagal dibentuk di \(item.identifier)")
                // Atribusi wajib terisi untuk lisensi yang mensyaratkannya.
                #expect(
                    tracks.allSatisfy { !$0.license.requiresAttribution || !$0.attribution.isEmpty },
                    "atribusi kosong padahal lisensinya mewajibkan, di \(item.identifier)"
                )
            } catch MusicSourceError.noAudioFiles {
                // Wajar: sebagian item memang tidak berisi audio.
                continue
            }
        }
    }
}
