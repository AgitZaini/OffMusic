import Foundation
import Testing
import GRDB
@testable import LibraryKit

@Suite("Perpindahan wadah aplikasi")
struct ContainerRelocationTests {

    private let oldHome = "/wadah/LAMA"
    private let newHome = "/wadah/BARU"

    private var newDownloadFolder: URL {
        URL(fileURLWithPath: newHome + "/Documents/Musik", isDirectory: true)
    }

    private func relocate(_ database: LibraryDatabase) throws {
        try database.relocateContainer(home: newHome, downloadFolder: newDownloadFolder)
    }

    private func folderPaths(_ database: LibraryDatabase) async throws -> [String] {
        try await database.writer.read { db in
            try String.fetchAll(db, sql: "SELECT path FROM library_folders ORDER BY path")
        }
    }

    @Test("path track, sampul, folder, dan unduhan ikut pindah ke wadah baru")
    func rewritesEveryStoredPath() async throws {
        let database = try LibraryDatabase.inMemory()
        let store = LibraryStore(database: database)
        let folders = FolderStore(database: database)

        try await folders.add(path: oldHome + "/Documents/Musik")
        let id = try await store.upsertTrack(TrackDraft(
            title: "Gunslinger",
            albumTitle: "Avenged Sevenfold",
            filePath: oldHome + "/Documents/Musik/a b/lagu_1.mp3",
            source: "archive_org",
            sourceID: "item",
            sourceFile: "lagu_1.mp3"
        ))
        try await database.writer.write { [oldHome] db in
            try db.execute(sql: "UPDATE albums SET artwork_path = ?", arguments: [
                oldHome + "/Library/Caches/OffMusic/Artwork/a.png"
            ])
            try db.execute(sql: """
                INSERT INTO downloads (identifier, file_name, url, display_title, dest_path, temp_path)
                VALUES ('item', 'lagu_2.mp3', 'https://contoh/', 'Lagu', ?, ?)
                """, arguments: [
                    oldHome + "/Documents/Musik/lagu_2.mp3",
                    oldHome + "/Documents/Musik/lagu_2.mp3.partial"
                ])
        }

        try relocate(database)

        let track = try #require(try await store.track(id: id))
        #expect(track.filePath == newHome + "/Documents/Musik/a b/lagu_1.mp3")
        #expect(track.artworkPath == newHome + "/Library/Caches/OffMusic/Artwork/a.png")
        #expect(try await folderPaths(database) == [newHome + "/Documents/Musik"])

        let paths = try await database.writer.read { db in
            let row = try #require(try Row.fetchOne(db, sql: "SELECT dest_path, temp_path FROM downloads"))
            return (destination: row["dest_path"] as String, temporary: row["temp_path"] as String)
        }
        #expect(paths.destination == newHome + "/Documents/Musik/lagu_2.mp3")
        #expect(paths.temporary == newHome + "/Documents/Musik/lagu_2.mp3.partial")
    }

    @Test("folder wadah lama yang tertinggal digabung ke folder yang sudah terdaftar")
    func mergesStaleFolderIntoCurrentOne() async throws {
        let database = try LibraryDatabase.inMemory()
        let folders = FolderStore(database: database)
        try await folders.add(path: oldHome + "/Documents/Musik")
        try await folders.add(path: newHome + "/Documents/Musik")

        try relocate(database)

        #expect(try await folderPaths(database) == [newHome + "/Documents/Musik"])
    }

    @Test("path di luar wadah lama tidak disentuh")
    func leavesOtherPathsAlone() async throws {
        let database = try LibraryDatabase.inMemory()
        let store = LibraryStore(database: database)
        try await FolderStore(database: database).add(path: oldHome + "/Documents/Musik")
        let id = try await store.upsertTrack(TrackDraft(
            title: "Lokal", filePath: "/wadah/LAMA-lain/lagu.mp3"
        ))

        try relocate(database)

        let track = try #require(try await store.track(id: id))
        #expect(track.filePath == "/wadah/LAMA-lain/lagu.mp3")
    }

    @Test("folder pilihan pengguna tidak dianggap folder unduhan wadah lama")
    func ignoresBookmarkedFolder() async throws {
        let database = try LibraryDatabase.inMemory()
        let folders = FolderStore(database: database)
        let picked = "/Volumes/Eksternal/Documents/Musik"
        try await folders.add(path: picked, bookmark: Data([1, 2, 3]))

        try relocate(database)

        #expect(try await folderPaths(database) == [picked])
    }

    @Test("folder yang masih ada di disk tidak dipindahkan")
    func keepsFolderThatStillExists() async throws {
        let existing = FileManager.default.temporaryDirectory
            .appendingPathComponent("OffMusicUji-\(UUID().uuidString)/Documents/Musik", isDirectory: true)
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(
                at: existing.deletingLastPathComponent().deletingLastPathComponent()
            )
        }

        let database = try LibraryDatabase.inMemory()
        let folders = FolderStore(database: database)
        try await folders.add(path: existing.path)
        let kept = try await folderPaths(database)

        try relocate(database)

        #expect(try await folderPaths(database) == kept)
    }

    @Test("dijalankan ulang tanpa perpindahan tidak mengubah apa pun")
    func isIdempotent() async throws {
        let database = try LibraryDatabase.inMemory()
        try await FolderStore(database: database).add(path: newHome + "/Documents/Musik")

        try relocate(database)
        try relocate(database)

        #expect(try await folderPaths(database) == [newHome + "/Documents/Musik"])
    }
}
