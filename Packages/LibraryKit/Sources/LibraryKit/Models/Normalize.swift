import Foundation

/// Normalisasi teks untuk kolom `sort_name` dan `sort_title`.
///
/// Kolom-kolom itu bukan untuk ditampilkan — mereka kunci pencocokan. Dua ejaan
/// berbeda dari artis yang sama (`"The Beatles"` dan `"Beatles, The"`) harus
/// jatuh ke baris `artists` yang sama, kalau tidak perpustakaan akan penuh
/// duplikat yang kelihatan identik di layar.
public enum Normalize {

    /// lowercase, tanpa awalan artikel, tanpa tanda baca, spasi dirapatkan.
    ///
    ///     "The Beatles"        → "beatles"
    ///     "Beatles, The"       → "beatles"
    ///     "Sigur Rós"          → "sigur ros"
    ///     "Godspeed You! Black Emperor" → "godspeed you black emperor"
    public static func sortKey(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        text = stripTrailingArticle(text)
        text = stripLeadingArticle(text)

        // Diakritik dibuang supaya "Sigur Rós" dan "Sigur Ros" bertemu.
        text = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)

        // Tanda baca jadi spasi, bukan dihapus: "rock/pop" tidak boleh menyatu
        // menjadi "rockpop".
        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        text = String(text.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })

        return text.split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
    }

    /// Artikel di depan — bahasa Inggris saja, karena itu yang muncul di tag
    /// musik. Jangan tambah bahasa lain tanpa alasan: membuang "la" atau "el"
    /// akan merusak judul yang memang diawali kata itu.
    private static let leadingArticles = ["the ", "a ", "an "]

    private static func stripLeadingArticle(_ text: String) -> String {
        for article in leadingArticles where text.hasPrefix(article) {
            return String(text.dropFirst(article.count))
        }
        return text
    }

    /// Bentuk katalog perpustakaan: `"Beatles, The"`.
    private static func stripTrailingArticle(_ text: String) -> String {
        for article in leadingArticles {
            let suffix = ", " + article.trimmingCharacters(in: .whitespaces)
            if text.hasSuffix(suffix) {
                return String(text.dropLast(suffix.count))
            }
        }
        return text
    }

    /// Judul kosong tetap butuh kunci yang stabil, kalau tidak setiap track
    /// tanpa judul akan bertabrakan di index unik.
    public static func sortKeyOrFallback(_ raw: String?, fallback: String) -> String {
        guard let raw else { return sortKey(fallback) }
        let key = sortKey(raw)
        return key.isEmpty ? sortKey(fallback) : key
    }
}
