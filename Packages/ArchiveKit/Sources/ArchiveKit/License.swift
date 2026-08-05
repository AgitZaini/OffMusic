import Foundation

/// Lisensi sebuah item, hasil penguraian `licenseurl`.
///
/// Ini bukan formalitas hukum yang bisa ditunda: CC-BY mewajibkan atribusi, dan
/// kredit yang hilang membuat pemakaiannya tidak sah. `code` dan teks atribusi
/// wajib ikut tersimpan ke baris track saat diunduh.
public struct License: Sendable, Equatable, Hashable {
    /// Kode yang bisa dibaca, misalnya `"CC-BY-4.0"`, `"publicdomain"`,
    /// `"CC0-1.0"`, `"unknown"`, atau `"etree-taper"`.
    public let code: String

    /// `licenseurl` aslinya, kalau ada.
    public let url: String?

    public let requiresAttribution: Bool

    public init(code: String, url: String?, requiresAttribution: Bool) {
        self.code = code
        self.url = url
        self.requiresAttribution = requiresAttribution
    }

    /// Default konservatif untuk item tanpa `licenseurl`.
    ///
    /// Banyak item lama tidak punya field lisensi sama sekali, dan menganggapnya
    /// bebas pakai itu salah. Karena itu `requiresAttribution` tetap `true`.
    public static let unknown = License(
        code: "unknown",
        url: nil,
        requiresAttribution: true
    )

    /// Koleksi `etree` berisi rekaman konser live di bawah kebijakan izin taper,
    /// bukan Creative Commons. Boleh diunduh dan didengarkan, tapi jangan
    /// diasumsikan boleh diredistribusi.
    public static func etreeTaper(url: String?) -> License {
        License(code: "etree-taper", url: url, requiresAttribution: true)
    }

    /// Menguraikan `licenseurl` dengan membaca segmen path-nya.
    ///
    ///     .../licenses/by-nc-sa/3.0/     → CC-BY-NC-SA-3.0, wajib atribusi
    ///     .../publicdomain/zero/1.0/     → CC0-1.0,         tidak wajib
    ///     .../publicdomain/mark/1.0/     → publicdomain,    tidak wajib
    ///     tidak ada                      → unknown,         wajib (konservatif)
    public static func parse(_ licenseURL: String?) -> License {
        guard
            let licenseURL,
            case let trimmed = licenseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else {
            return .unknown
        }

        // Bekerja langsung pada string: sebagian licenseurl di Internet Archive
        // tidak lolos URLComponents (spasi, skema hilang, dan sejenisnya).
        let segments = trimmed
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/")
            .map { $0.lowercased() }

        if let pdIndex = segments.firstIndex(of: "publicdomain") {
            let next = segments.dropFirst(pdIndex + 1).first
            // /zero/ adalah CC0 — pelepasan hak, bukan sekadar penandaan.
            let code = (next == "zero") ? "CC0-1.0" : "publicdomain"
            return License(code: code, url: trimmed, requiresAttribution: false)
        }

        if let licIndex = segments.firstIndex(of: "licenses") {
            let rest = Array(segments.dropFirst(licIndex + 1))
            guard let kind = rest.first, !kind.isEmpty else { return .unknown }

            var code = "CC-" + kind.uppercased()
            // Versi opsional: sebagian URL berhenti di /licenses/by/.
            if let version = rest.dropFirst().first, version.first?.isNumber == true {
                code += "-" + version
            }
            return License(code: code, url: trimmed, requiresAttribution: true)
        }

        // Bentuk yang tidak dikenal — jangan tebak, perlakukan konservatif.
        return License(code: "unknown", url: trimmed, requiresAttribution: true)
    }
}
