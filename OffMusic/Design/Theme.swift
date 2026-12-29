import SwiftUI

/// Bahasa visual aplikasi: lavender lembut, permukaan membulat besar, aksen
/// ungu pekat. Diturunkan dari referensi desain, tapi ditata ulang untuk macOS
/// — jendela lebar dengan sidebar, bukan layar ponsel bertumpuk.
///
/// Semua warna punya varian gelap. Pengguna macOS mengharapkan aplikasi
/// mengikuti tema sistem, dan memaksa satu tema terang membuatnya menyilaukan
/// saat dipakai malam hari.
enum Theme {
    // Tinta tetap pada ilustrasi dan tombol dengan teks putih di kedua tema.
    static let ink = Color(red: 0.102, green: 0.078, blue: 0.161)
    static let violet = Color(red: 0.427, green: 0.157, blue: 0.851)
    static let lilac = Color(red: 0.796, green: 0.741, blue: 0.898)

    // MARK: - Warna

    enum Colors {
        /// Latar jendela paling belakang.
        static let canvas = adaptive(
            light: Color(red: 0.831, green: 0.788, blue: 0.906),
            dark: Color(red: 0.086, green: 0.071, blue: 0.129)
        )

        /// Permukaan kartu dan panel.
        static let surface = adaptive(
            light: Color(red: 0.906, green: 0.878, blue: 0.949),
            dark: Color(red: 0.137, green: 0.114, blue: 0.196)
        )

        /// Permukaan yang naik satu tingkat — baris terpilih, kolom pencarian.
        static let surfaceRaised = adaptive(
            light: Color(red: 0.949, green: 0.933, blue: 0.976),
            dark: Color(red: 0.180, green: 0.153, blue: 0.251)
        )

        /// Aksen utama. Dipakai tombol putar, penanda posisi, dan tautan.
        static let accent = adaptive(
            light: Theme.violet,
            dark: Color(red: 0.612, green: 0.396, blue: 0.949)
        )

        static let accentSoft = adaptive(
            light: Color(red: 0.427, green: 0.157, blue: 0.851).opacity(0.14),
            dark: Color(red: 0.612, green: 0.396, blue: 0.949).opacity(0.22)
        )

        static let textPrimary = adaptive(
            light: Theme.ink,
            dark: Color(red: 0.961, green: 0.949, blue: 0.988)
        )

        static let textSecondary = adaptive(
            light: Color(red: 0.353, green: 0.310, blue: 0.443),
            dark: Color(red: 0.694, green: 0.663, blue: 0.769)
        )

        static let separator = adaptive(
            light: Color(red: 0.102, green: 0.078, blue: 0.161).opacity(0.08),
            dark: Color.white.opacity(0.08)
        )

        /// Latar pengganti saat album belum punya sampul.
        static let artworkPlaceholder = adaptive(
            light: Theme.lilac,
            dark: Color(red: 0.220, green: 0.184, blue: 0.310)
        )

        private static func adaptive(light: Color, dark: Color) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return NSColor(isDark ? dark : light)
            })
        }
    }

    // MARK: - Bentuk & jarak

    enum Radius {
        static let card: CGFloat = 22
        static let tile: CGFloat = 16
        static let row: CGFloat = 12
        /// Tombol pil: setengah tingginya.
        static let pill: CGFloat = 999
    }

    enum Spacing {
        static let xs: CGFloat = 6
        static let sm: CGFloat = 10
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 36
    }

    // MARK: - Tipografi

    enum Fonts {
        static let screenTitle = Font.system(size: 28, weight: .bold, design: .rounded)
        static let sectionTitle = Font.system(size: 17, weight: .semibold, design: .rounded)
        static let cardTitle = Font.system(size: 15, weight: .semibold, design: .rounded)
        static let body = Font.system(size: 13, weight: .regular, design: .rounded)
        static let caption = Font.system(size: 11, weight: .medium, design: .rounded)
        static let eyebrow = Font.system(size: 10, weight: .bold, design: .rounded)
        static let nowPlayingTitle = Font.system(size: 26, weight: .bold, design: .rounded)
        static let monoTime = Font.system(size: 11, weight: .medium, design: .monospaced)
    }
}

// MARK: - Pengubah bersama

extension View {
    /// Permukaan kartu standar.
    func cardSurface(radius: CGFloat = Theme.Radius.card) -> some View {
        background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Memformat durasi menjadi `m:ss` atau `j:mm:ss`.
enum TimeFormat {
    static func string(milliseconds: Int) -> String {
        string(seconds: Double(milliseconds) / 1000)
    }

    static func string(seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}
