import AVFoundation
import Foundation
import LibraryKit

/// Menyalin berkas yang dipilih saja. Folder Downloads tidak didaftarkan
/// sebagai perpustakaan dan berkas asal tidak dipindahkan.
struct LocalAudioImporter: Sendable {
    let destination: URL
    let libraryFolders: [URL]

    struct Result: Sendable {
        var added = 0
        var existing = 0
        var failures: [String] = []

        var summary: String {
            var parts = [String]()
            if added > 0 { parts.append("\(added) berkas disalin") }
            if existing > 0 { parts.append("\(existing) sudah ada di folder musik") }
            if let first = failures.first { parts.append("\(failures.count) gagal. \(first)") }
            return parts.joined(separator: " · ")
        }
    }

    enum ImportError: LocalizedError {
        case invalidAudio

        var errorDescription: String? { "Format tidak didukung atau audio tidak dapat dibaca." }
    }

    func importFiles(_ urls: [URL]) async -> Result {
        let roots = (libraryFolders + [destination]).map { FolderStore.normalize($0.path) + "/" }
        var result = Result()
        for url in urls {
            do {
                let copied = try SecurityScopedFolder.withAccess(to: url) {
                    try copyIfNeeded(url, roots: roots)
                }
                if copied { result.added += 1 } else { result.existing += 1 }
            } catch {
                result.failures.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        return result
    }

    private func copyIfNeeded(_ url: URL, roots: [String]) throws -> Bool {
        guard url.isFileURL, MetadataReader.isAudioFile(url),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              let audio = try? AVAudioFile(forReading: url), audio.length > 0 else {
            throw ImportError.invalidAudio
        }
        let path = FolderStore.normalize(url.path)
        guard !roots.contains(where: path.hasPrefix) else { return false }

        let files = FileManager.default
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        let name = url.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let stem = name.isEmpty ? "Audio" : name
        var target = destination.appendingPathComponent(stem).appendingPathExtension(url.pathExtension)
        var number = 2
        while files.fileExists(atPath: target.path) {
            if files.contentsEqual(atPath: url.path, andPath: target.path) { return false }
            target = destination.appendingPathComponent("\(stem) (\(number))").appendingPathExtension(url.pathExtension)
            number += 1
        }

        let partial = destination.appendingPathComponent(UUID().uuidString + ".partial")
        defer { try? files.removeItem(at: partial) }
        try files.copyItem(at: url, to: partial)
        try files.moveItem(at: partial, to: target)
        return true
    }
}
