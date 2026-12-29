import Foundation

/// Hanya tujuan web publik yang dibuka oleh peramban pilihan pengguna.
enum SoundCloudLink {
    enum InvalidLink: LocalizedError {
        case unsupported

        var errorDescription: String? {
            "Gunakan tautan HTTPS dari SoundCloud atau masukkan judul lagu."
        }
    }

    private static let hosts = ["soundcloud.com", "www.soundcloud.com", "m.soundcloud.com", "on.soundcloud.com"]

    static func destination(for input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = text.split(separator: "/").first?.lowercased() ?? ""
        let candidate = hosts.contains(host) ? "https://" + text : text
        if candidate.contains("://") || candidate.hasPrefix("//") ||
            (!text.contains(" ") && URLComponents(string: candidate)?.scheme != nil) {
            guard let url = URL(string: candidate),
                  url.scheme?.lowercased() == "https",
                  hosts.contains(url.host?.lowercased() ?? ""),
                  url.user == nil, url.password == nil, url.port == nil else {
                throw InvalidLink.unsupported
            }
            return url
        }

        var search = URLComponents()
        search.scheme = "https"
        search.host = "soundcloud.com"
        if !text.isEmpty {
            search.path = "/search/sounds"
            search.queryItems = [URLQueryItem(name: "q", value: text)]
            // Formulir pencarian web membaca tanda + sebagai spasi.
            search.percentEncodedQuery = search.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = search.url else { throw InvalidLink.unsupported }
        return url
    }
}
