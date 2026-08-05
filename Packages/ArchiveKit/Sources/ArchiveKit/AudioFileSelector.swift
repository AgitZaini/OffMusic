import Foundation

// Memilih satu berkas audio terbaik per track logis dari satu item
// Internet Archive.
//
// Satu item bisa berisi puluhan berkas: audio asli, beberapa derivative dengan
// bitrate berbeda, plus sampah (spectrogram, torrent, thumbnail, fingerprint).
// Alurnya tiga langkah — saring, kelompokkan, pilih — lalu satu langkah keempat
// yang paling mudah terlupakan: gabungkan metadatanya.

/// Satu track logis yang sudah dipilih varian berkasnya dan sudah digabung
/// metadatanya.
struct ResolvedAudioFile: Sendable, Equatable {
    /// Nama berkas varian yang akan diunduh.
    let fileName: String
    let format: String?
    let sizeBytes: Int?
    let md5: String?

    // Field di bawah ini bisa berasal dari berkas lain dalam grup yang sama —
    // lihat `AudioFileSelector.merge`.
    let title: String?
    let artist: String?
    let album: String?
    let albumArtist: String?
    let trackNo: Int?
    let discNo: Int?
    let durationMS: Int?
    let genre: String?
    let year: Int?
}

enum AudioFileSelector {

    // MARK: - Alur utama

    /// Saring → kelompokkan → pilih → gabungkan → urutkan.
    static func resolve(
        files: [IAFile],
        quality: QualityPreference
    ) -> [ResolvedAudioFile] {
        let audioFiles = filter(files)
        guard !audioFiles.isEmpty else { return [] }

        let groups = group(audioFiles)
        let resolved = groups.map { group -> ResolvedAudioFile in
            let chosen = pick(from: group, quality: quality)
            return merge(chosen: chosen, group: group)
        }
        return sort(resolved)
    }

    // MARK: - 1. Saring

    /// Ekstensi audio yang dikenal. Ini penentu akhir: daftar `format` dari
    /// Internet Archive tidak lengkap, jadi format tak dikenal tidak boleh
    /// otomatis membuang berkas yang ekstensinya jelas audio.
    static let audioExtensions: Set<String> = [
        "mp3", "flac", "ogg", "oga", "opus", "m4a", "m4b", "mp4",
        "aac", "wav", "wave", "aif", "aiff", "aifc", "shn", "ape", "wma", "alac"
    ]

    /// Nilai `format` yang jelas bukan audio. Daftar ini sengaja tidak
    /// diandalkan sendirian — lihat `audioExtensions`.
    static let nonAudioFormats: Set<String> = [
        "metadata", "item tile", "png", "jpeg", "jpg", "gif",
        "archive bittorrent", "columbia peaks", "spectrogram",
        "essentia high gpu", "essentia low gpu", "text", "web page",
        "unknown", "json", "xml", "checksums", "log", "cue"
    ]

    static func filter(_ files: [IAFile]) -> [IAFile] {
        files.filter { file in
            let name = (file.name as NSString).lastPathComponent
            let lowerName = name.lowercased()

            // Berkas internal Internet Archive.
            guard !lowerName.hasPrefix("__") else { return false }

            // Pratinjau 30 detik buatan Internet Archive, bukan lagu utuh —
            // dibuang meskipun ekstensinya audio.
            guard !lowerName.hasPrefix("sample.") else { return false }

            let ext = (lowerName as NSString).pathExtension
            guard audioExtensions.contains(ext) else { return false }

            if let format = file.format?.first?.lowercased(),
               nonAudioFormats.contains(format) {
                return false
            }
            return true
        }
    }

    // MARK: - 2. Kelompokkan varian per track logis

    /// Derivative menunjuk induknya lewat field `original`. Kalau field itu
    /// kosong, dipakai nama berkas tanpa ekstensi — dengan sufiks bitrate
    /// dibuang, supaya `lagu_64kb.mp3` tidak terpisah dari `lagu.mp3`.
    static func groupKey(for file: IAFile) -> String {
        let basis = file.original?.first ?? file.name
        let stem = ((basis as NSString).lastPathComponent as NSString).deletingPathExtension
        return stripBitrateSuffix(stem).lowercased()
    }

    /// Membuang sufiks seperti `_64kb`, `_128kbps`, `_vbr` di akhir nama.
    static func stripBitrateSuffix(_ stem: String) -> String {
        // kb(ps)? — bukan kbps?, yang keliru berarti "kbp" plus "s" opsional
        // dan karena itu tidak cocok dengan sufiks "_64kb" yang paling umum.
        let patterns = [
            #"_\d+kb(ps)?$"#,
            #"_vbr$"#,
            #"_\d+k$"#
        ]
        var result = stem
        for pattern in patterns {
            if let range = result.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                result.removeSubrange(range)
            }
        }
        return result
    }

    /// Mengembalikan grup dengan urutan yang stabil — urutan kemunculan berkas
    /// pertama tiap grup di dalam item.
    static func group(_ files: [IAFile]) -> [[IAFile]] {
        var order: [String] = []
        var buckets: [String: [IAFile]] = [:]

        for file in files {
            let key = groupKey(for: file)
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            buckets[key]?.append(file)
        }
        return order.compactMap { buckets[$0] }
    }

    // MARK: - 3. Pilih satu varian per grup

    static let losslessExtensions: Set<String> = [
        "flac", "wav", "wave", "aif", "aiff", "aifc", "shn", "ape", "alac"
    ]

    static func isLossless(_ file: IAFile) -> Bool {
        let ext = ((file.name as NSString).pathExtension).lowercased()
        return losslessExtensions.contains(ext)
    }

    static func pick(from group: [IAFile], quality: QualityPreference) -> IAFile {
        precondition(!group.isEmpty, "grup berkas tidak boleh kosong")

        switch quality {
        case .lossless:
            let lossless = group.filter(isLossless)
            // Dalam format yang sama, berkas lebih besar berarti bitrate lebih tinggi.
            return largest(lossless) ?? largest(group) ?? group[0]

        case .balanced:
            // Lossy terbaik. Kalau item cuma punya lossless, pakai itu.
            let lossy = group.filter { !isLossless($0) }
            return largest(lossy) ?? largest(group) ?? group[0]

        case .smallest:
            return smallest(group) ?? group[0]
        }
    }

    private static func largest(_ files: [IAFile]) -> IAFile? {
        files.max { lhs, rhs in (lhs.sizeBytes ?? 0) < (rhs.sizeBytes ?? 0) }
    }

    private static func smallest(_ files: [IAFile]) -> IAFile? {
        files.min { lhs, rhs in (lhs.sizeBytes ?? .max) < (rhs.sizeBytes ?? .max) }
    }

    // MARK: - 4. Gabungkan metadata

    /// **Jebakan utama proyek ini.**
    ///
    /// Judul, nomor track, album, dan artis hanya menempel pada berkas dengan
    /// `source: "original"`. Berkas derivative cuma membawa `name`, `format`,
    /// `size`, dan `original`.
    ///
    /// Jadi begitu langkah 3 memilih varian derivative — sering terjadi pada
    /// mode `.balanced`, karena aslinya FLAC dan yang dipilih MP3 — seluruh
    /// metadatanya hilang. Gejalanya tidak langsung terlihat: aplikasi tetap
    /// jalan, unduhan tetap berhasil, tapi nomor track jadi nil, judul jatuh ke
    /// nama berkas, dan urutan album jadi acak.
    ///
    /// Berkas yang diunduh berasal dari varian terpilih; metadatanya berasal
    /// dari donor.
    static func merge(chosen: IAFile, group: [IAFile]) -> ResolvedAudioFile {
        // Urutan donor: `original` lebih dulu, lalu yang field-nya paling lengkap.
        let donors = group.sorted { lhs, rhs in
            if lhs.isOriginal != rhs.isOriginal { return lhs.isOriginal }
            return metadataCompleteness(lhs) > metadataCompleteness(rhs)
        }

        /// Nilai pertama yang ada di antara varian terpilih lalu para donor.
        func firstValue(_ field: (IAFile) -> IAValue?) -> String? {
            if let own = field(chosen)?.joined() { return own }
            for donor in donors {
                if let value = field(donor)?.joined() { return value }
            }
            return nil
        }

        func firstInt(_ field: (IAFile) -> IAValue?, _ transform: (IAValue) -> Int?) -> Int? {
            if let own = field(chosen).flatMap(transform) { return own }
            for donor in donors {
                if let value = field(donor).flatMap(transform) { return value }
            }
            return nil
        }

        return ResolvedAudioFile(
            fileName: chosen.name,
            format: chosen.format?.first,
            sizeBytes: chosen.sizeBytes,
            md5: chosen.md5?.first,
            title: firstValue { $0.title },
            artist: firstValue { $0.artist },
            album: firstValue { $0.album },
            albumArtist: firstValue { $0.albumArtist },
            trackNo: firstInt({ $0.track }, { $0.trackNumber }),
            discNo: firstInt({ $0.disc }, { $0.intValue }),
            durationMS: firstInt({ $0.length }, { $0.durationMS }),
            genre: firstValue { $0.genre },
            year: firstInt({ $0.year }, { $0.yearValue })
        )
    }

    /// Berapa banyak field metadata yang terisi — dipakai mengurutkan donor
    /// ketika tidak ada berkas `original` dalam grup.
    static func metadataCompleteness(_ file: IAFile) -> Int {
        let fields: [IAValue?] = [
            file.title, file.artist, file.album, file.albumArtist,
            file.track, file.disc, file.genre, file.year, file.length
        ]
        return fields.reduce(0) { $0 + (($1?.first != nil) ? 1 : 0) }
    }

    // MARK: - 5. Urutkan

    /// Disc dulu, lalu nomor track.
    ///
    /// Track tanpa nomor ditempatkan di akhir **seluruh daftar**, bukan di akhir
    /// disc-nya sendiri — karena itulah pemeriksaan `trackNo == nil` jadi kunci
    /// pertama, mendahului disc. Kalau disc yang didahulukan, satu track tanpa
    /// nomor akan menyelip di tengah, antara disc 1 dan disc 2.
    ///
    /// Berkas yang nomornya sama persis diurutkan dengan perbandingan natural
    /// pada nama berkas, supaya `track2` datang sebelum `track10`.
    static func sort(_ files: [ResolvedAudioFile]) -> [ResolvedAudioFile] {
        files.sorted { lhs, rhs in
            let lhsUnnumbered = lhs.trackNo == nil
            let rhsUnnumbered = rhs.trackNo == nil
            if lhsUnnumbered != rhsUnnumbered { return rhsUnnumbered }

            // Disc kosong berarti album satu keping.
            let lhsDisc = lhs.discNo ?? 1
            let rhsDisc = rhs.discNo ?? 1
            if lhsDisc != rhsDisc { return lhsDisc < rhsDisc }

            if let l = lhs.trackNo, let r = rhs.trackNo, l != r { return l < r }

            return naturalCompare(lhs.fileName, rhs.fileName)
        }
    }

    /// Perbandingan natural: potongan angka dibandingkan sebagai angka, bukan
    /// teks, sehingga `track2` < `track10`.
    static func naturalCompare(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.numeric, .caseInsensitive]) == .orderedAscending
    }
}
