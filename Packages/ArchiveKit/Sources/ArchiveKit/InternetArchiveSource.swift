import Foundation

/// Klien Internet Archive: pencarian, metadata item, dan pemetaan ke model domain.
///
/// API-nya gratis dan tanpa autentikasi, tapi Internet Archive adalah organisasi
/// nirlaba dan meminta setiap klien mengirim `User-Agent` yang menyebut nama
/// aplikasi dan kontak — lihat `init(userAgent:session:)`.
public struct InternetArchiveSource: MusicSource {

    public let sourceIdentifier = "archive_org"
    public let displayName = "Internet Archive"

    private let session: URLSession
    private let userAgent: String

    /// Jumlah hasil per halaman.
    public static let defaultRowsPerPage = 40

    /// `advancedsearch.php` hanya melayani hasil terurut sampai baris ke-10.000.
    /// Untuk menelusuri koleksi lebih dalam, pindah ke endpoint `scrape` yang
    /// berbasis cursor.
    public static let sortedPaginationLimit = 10_000

    /// Internet Archive meminta `User-Agent` yang menyebut nama aplikasi **dan
    /// kontak**. Default ini belum memuat kontak — isi lewat parameter sebelum
    /// dipakai di luar pengembangan lokal.
    public static let defaultUserAgent = "OffMusic/0.1 (pemutar musik offline untuk macOS)"

    public init(
        userAgent: String = InternetArchiveSource.defaultUserAgent,
        session: URLSession = .shared
    ) {
        self.userAgent = userAgent
        self.session = session
    }

    // MARK: - Pencarian

    public func search(query: String, page: Int) async throws -> SearchResults {
        try await search(query: query, page: page, rows: Self.defaultRowsPerPage)
    }

    public func search(query: String, page: Int, rows: Int) async throws -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MusicSourceError.invalidQuery(reason: "kata kunci kosong")
        }
        guard page >= 1 else {
            throw MusicSourceError.invalidQuery(reason: "nomor halaman dimulai dari 1")
        }

        let url = try searchURL(query: trimmed, page: page, rows: rows)
        let data = try await fetch(url)

        let decoded: IASearchResponse
        do {
            decoded = try JSONDecoder().decode(IASearchResponse.self, from: data)
        } catch {
            throw MusicSourceError.decoding(description: String(describing: error))
        }

        let items = decoded.response.docs.map(Self.makeItem)
        return SearchResults(
            items: items,
            totalFound: decoded.response.numFound,
            page: page,
            reachedPaginationLimit: page * rows >= Self.sortedPaginationLimit
        )
    }

    /// Penyaring mediatype.
    ///
    /// `mediatype:audio` saja **tidak cukup**: item di koleksi `etree` — rekaman
    /// konser live, ratusan ribu item — bermediatype `etree`, bukan `audio`.
    /// Menyaring hanya dengan `audio` membuat seluruh koleksi itu tidak pernah
    /// muncul di hasil pencarian.
    ///
    /// Ini juga berarti contoh query di `api-shapes.md`
    /// (`mediatype:audio AND collection:etree AND ...`) mengembalikan nol hasil.
    static let mediatypeFilter = "(mediatype:audio OR mediatype:etree)"

    /// Minta hanya field yang dipakai lewat parameter `fl[]` berulang —
    /// respons defaultnya sangat besar.
    func searchURL(query: String, page: Int, rows: Int) throws -> URL {
        var components = URLComponents(string: "https://archive.org/advancedsearch.php")!
        var items = [
            URLQueryItem(name: "q", value: "\(Self.mediatypeFilter) AND (\(query))"),
            URLQueryItem(name: "rows", value: String(rows)),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "output", value: "json")
        ]
        for field in ["identifier", "title", "creator", "collection", "licenseurl", "year", "date", "downloads"] {
            items.append(URLQueryItem(name: "fl[]", value: field))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw MusicSourceError.invalidQuery(reason: "URL pencarian tidak bisa dibentuk")
        }
        return url
    }

    static func makeItem(from doc: IADoc) -> RemoteItem {
        let collections = doc.collection?.values ?? []
        return RemoteItem(
            identifier: doc.identifier,
            title: doc.title?.joined() ?? doc.identifier,
            creator: doc.creator?.joined(),
            collections: collections,
            year: doc.year?.yearValue ?? doc.date?.yearValue,
            license: resolveLicense(licenseURL: doc.licenseurl?.first, collections: collections),
            downloads: doc.downloads?.intValue
        )
    }

    // MARK: - Metadata item

    public func tracks(
        forItem identifier: String,
        quality: QualityPreference
    ) async throws -> [RemoteTrack] {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MusicSourceError.invalidQuery(reason: "identifier item kosong")
        }

        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .iaPathSegment) ?? trimmed
        guard let url = URL(string: "https://archive.org/metadata/\(encoded)") else {
            throw MusicSourceError.invalidQuery(reason: "identifier item tidak valid")
        }

        let data = try await fetch(url)

        let envelope: IAMetadataEnvelope
        do {
            envelope = try JSONDecoder().decode(IAMetadataEnvelope.self, from: data)
        } catch {
            throw MusicSourceError.decoding(description: String(describing: error))
        }

        // Item yang tidak ada mengembalikan `{}` dengan status 200, bukan 404.
        guard !envelope.isEmpty else {
            throw MusicSourceError.notFound(identifier: trimmed)
        }

        let resolved = AudioFileSelector.resolve(files: envelope.files ?? [], quality: quality)

        // Dibedakan dari notFound: item ini ada, hanya tidak berisi audio.
        guard !resolved.isEmpty else {
            throw MusicSourceError.noAudioFiles(identifier: trimmed)
        }

        return resolved.map {
            Self.makeTrack(from: $0, itemIdentifier: trimmed, metadata: envelope.metadata)
        }
    }

    static func makeTrack(
        from file: ResolvedAudioFile,
        itemIdentifier: String,
        metadata: IAItemMetadata?
    ) -> RemoteTrack {
        let collections = metadata?.collection?.values ?? []
        let license = resolveLicense(
            licenseURL: metadata?.licenseurl?.first,
            collections: collections
        )

        let itemTitle = metadata?.title?.joined()
        let itemCreator = metadata?.creator?.joined()

        // Judul jatuh ke nama berkas yang dirapikan kalau item tidak punya
        // metadata sama sekali.
        let title = file.title ?? IAParse.titleFromFileName(file.fileName)
        let artist = file.artist ?? itemCreator

        return RemoteTrack(
            itemIdentifier: itemIdentifier,
            fileName: file.fileName,
            title: title,
            artist: artist,
            album: file.album ?? itemTitle,
            // Album artist, bukan track artist — inilah yang mencegah kompilasi
            // "Various Artists" pecah berantakan saat dikelompokkan di LibraryKit.
            albumArtist: file.albumArtist ?? itemCreator,
            trackNo: file.trackNo,
            discNo: file.discNo,
            durationMS: file.durationMS,
            genre: file.genre,
            year: file.year ?? metadata?.year?.yearValue ?? metadata?.date?.yearValue,
            format: file.format,
            sizeBytes: file.sizeBytes,
            md5: file.md5,
            license: license,
            attribution: makeAttribution(
                artist: artist,
                itemTitle: itemTitle,
                itemIdentifier: itemIdentifier,
                license: license
            )
        )
    }

    /// Koleksi `etree` berisi rekaman konser live di bawah kebijakan izin taper,
    /// bukan Creative Commons — jangan diasumsikan boleh diredistribusi.
    /// Kalau item etree memang punya `licenseurl`, lisensi itu yang dipakai.
    static func resolveLicense(licenseURL: String?, collections: [String]) -> License {
        let parsed = License.parse(licenseURL)
        if parsed.code == "unknown",
           collections.contains(where: { $0.lowercased() == "etree" }) {
            return .etreeTaper(url: licenseURL)
        }
        return parsed
    }

    /// Teks kredit. Untuk lisensi yang mewajibkan atribusi, teks inilah yang
    /// wajib tampil di halaman detail track bersama tautan ke sumbernya.
    static func makeAttribution(
        artist: String?,
        itemTitle: String?,
        itemIdentifier: String,
        license: License
    ) -> String {
        var parts: [String] = []
        if let artist, !artist.isEmpty { parts.append(artist) }
        if let itemTitle, !itemTitle.isEmpty { parts.append("“\(itemTitle)”") }
        parts.append("(\(license.code))")

        let credit = parts.joined(separator: " — ")
        return "\(credit). Sumber: https://archive.org/details/\(itemIdentifier)"
    }

    // MARK: - Jaringan

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw MusicSourceError.network(description: error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { return data }

        switch http.statusCode {
        case 200..<300:
            return data
        case 429:
            // Hormati Retry-After kalau servernya mengirimkannya.
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw MusicSourceError.rateLimited(retryAfter: retryAfter)
        default:
            throw MusicSourceError.httpStatus(code: http.statusCode)
        }
    }
}
