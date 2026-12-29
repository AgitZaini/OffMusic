import SwiftUI
import AppKit
import LibraryKit
import PlayerKit
import ArchiveKit
import DownloadKit

/// Merender tampilan ke berkas PNG tanpa membuka jendela.
///
///     swift run OffMusic --snapshot <folder>
///
/// Ini menangkap hal yang tidak bisa dilihat dari membaca kode — tata letak yang
/// meleset, teks terpotong, kontras yang buruk — dan bisa dijalankan berulang
/// tanpa izin perekaman layar.
///
/// NSHostingView memberi viewport ke ScrollView dan merender kontrol AppKit
/// seperti TextField dan Menu yang tidak didukung ImageRenderer. Potret memakai
/// data contoh di memori dan tidak menjalankan pengunduh atau mesin audio.
@MainActor
enum Snapshot {

    static func run(outputDirectory: String) async {
        let directory = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let environment = AppEnvironment(inMemory: true)
        let libraryModel = LibraryViewModel(environment: environment)
        let discoverModel = DiscoverViewModel(environment: environment)
        let playlistModel = PlaylistViewModel(environment: environment)
        let samples = [
            ("Arus Pelan", "Biru Sore", ["Muara", "Berlayar", "Riak", "Pulau Kecil"]),
            ("Di Balik Pintu", "Laras Senja", ["Pukul Lima", "Rumah"]),
            ("Frekuensi", "Ruang Tengah", ["Sinyal", "Pendar", "Resonansi"]),
            ("Langit Utara", "Nara", ["Bintang", "Hujan"])
        ]
        do {
            for (index, sample) in samples.enumerated() {
                for (number, title) in sample.2.enumerated() {
                    try await environment.library.upsertTrack(TrackDraft(
                        title: title, artistName: sample.1, albumTitle: sample.0,
                        trackNo: number + 1, durationMS: 220_000 + number * 21_000, year: 2021 + index,
                        filePath: index == 3 && number == 1 ? nil : "/potret/\(title).flac"
                    ))
                }
            }
        } catch {
            print("Gagal menyiapkan potret: \(error)")
            return
        }
        await libraryModel.load()
        let sample = try? await environment.library.allTracks(limit: 1).first
        let playerModel = PlayerViewModel.snapshot(player: environment.player, track: sample)

        func write(_ name: String, size: CGSize, @ViewBuilder _ content: () -> some View) {
            let view = content()
                .environment(libraryModel)
                .environment(playerModel)
                .environment(playlistModel)
                .environment(discoverModel)
                .frame(width: size.width, height: size.height)
                .background(Theme.Colors.canvas)

            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                print("Gagal menyiapkan potret \(name)")
                return
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                print("gagal merender \(name)")
                return
            }
            do {
                let target = directory.appendingPathComponent("\(name).png")
                let partial = target.appendingPathExtension("partial")
                try png.write(to: partial, options: .atomic)
                if FileManager.default.fileExists(atPath: target.path) {
                    _ = try FileManager.default.replaceItemAt(target, withItemAt: partial)
                } else {
                    try FileManager.default.moveItem(at: partial, to: target)
                }
            } catch {
                print("Gagal menulis \(name): \(error)")
                return
            }
            print("ditulis: \(name).png")
        }

        func collection() -> some View {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    LibrarySidebar(section: .constant(.albums)).frame(width: 218)
                    LibraryView(onDiscover: {})
                }
                MiniPlayerBar(isNowPlayingOpen: .constant(false))
            }
        }

        let frame = CGSize(width: 1040, height: 660)
        write("01-perpustakaan", size: frame) {
            collection().environment(\.colorScheme, .light)
        }
        write("08-gelap", size: frame) {
            collection().environment(\.colorScheme, .dark)
        }
        write("02-sedang-diputar", size: CGSize(width: 320, height: 595)) {
            NowPlayingPanel(onClose: {})
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.Colors.surface)
        }

        await libraryModel.selectAlbum(libraryModel.albums.first?.id)
        if let album = libraryModel.selectedAlbum {
            write("03-detail-album", size: CGSize(width: 620, height: 560)) {
                AlbumDetailView(album: album)
            }
        }

        // Layar penemuan dan antrian unduhan.
        //
        // Datanya dibuat di database di memori, bukan dari jaringan dan bukan
        // dari database pengguna: potret harus bisa dijalankan berulang tanpa
        // koneksi dan tanpa menyentuh perpustakaan sungguhan.
        let sampleItems = [
            RemoteItem(
                identifier: "gd1977-05-08.sbd.hicks",
                title: "Grateful Dead Live at Barton Hall",
                creator: "Grateful Dead",
                collections: ["etree"],
                year: 1977,
                license: .etreeTaper(url: nil)
            ),
            RemoteItem(
                identifier: "IbertEscales",
                title: "IBERT: Escales",
                creator: "Artur Rodzinski, conductor",
                collections: ["78rpm"],
                year: 1945,
                license: License.parse("http://creativecommons.org/licenses/by-nc-sa/3.0/")
            ),
            RemoteItem(
                identifier: "netlabel-sampler",
                title: "Netlabel Sampler Vol. 3",
                creator: "Various Artists",
                collections: ["netlabels"],
                year: 2019,
                license: License.parse("http://creativecommons.org/publicdomain/zero/1.0/")
            )
        ]

        write("05-temukan", size: CGSize(width: 760, height: 420)) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                DiscoverHeader()
                Text("18.432 hasil di Internet Archive")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                ForEach(sampleItems) { ArchiveItemRow(item: $0) }
                Spacer()
            }
            .padding(Theme.Spacing.lg)
        }

        if let jobs = try? await Self.sampleDownloadJobs() {
            write("06-unduhan", size: CGSize(width: 760, height: 400)) {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Unduhan")
                            .font(Theme.Fonts.screenTitle)
                            .foregroundStyle(Theme.Colors.textPrimary)
                        Text("1 sedang berjalan · maksimal 2 bersamaan")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    ForEach(Array(jobs.enumerated()), id: \.element.id) { index, job in
                        DownloadRow(job: job, progress: [0.42, 0, 1][min(index, 2)],
                                    onCancel: {}, onRetry: {})
                    }
                    Spacer()
                }
                .padding(Theme.Spacing.lg)
            }
        }

        discoverModel.source = .soundCloud
        write("07-soundcloud", size: CGSize(width: 640, height: 458)) {
            DiscoverView().environment(\.colorScheme, .light)
        }
        write("04-kosong", size: CGSize(width: 640, height: 485)) {
            LibraryView(onDiscover: {}).environment(LibraryViewModel(environment: environment))
        }
    }
}

extension Snapshot {
    /// Antrian contoh di database di memori: satu berjalan, satu gagal dengan
    /// jadwal percobaan ulang, satu selesai.
    static func sampleDownloadJobs() async throws -> [DownloadJob] {
        let database = try LibraryDatabase.inMemory()
        let store = DownloadStore(database: database)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("OffMusicPotret", isDirectory: true)

        let tracks = [
            ("Bertha", "d1t01.flac", 18_400_000),
            ("Scarlet Begonias", "d1t02.flac", 22_100_000),
            ("Morning Dew", "d1t03.flac", 31_700_000)
        ]
        var ids: [Int64] = []
        for (title, file, size) in tracks {
            ids.append(try await store.enqueue(RemoteTrack(
                itemIdentifier: "gd1977-05-08.sbd.hicks",
                fileName: file,
                title: title,
                artist: "Grateful Dead",
                album: "Cornell 77",
                albumArtist: "Grateful Dead",
                sizeBytes: size,
                license: .etreeTaper(url: nil),
                attribution: "Grateful Dead — “Cornell 77” (etree-taper)."
            ), into: folder))
        }

        let jobIDs = ids
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE downloads SET status='downloading', bytes_done=7700000 WHERE id=?;
                """, arguments: [jobIDs[0]])
            try db.execute(sql: """
                UPDATE downloads SET status='failed', attempts=2,
                    error_message='Unduhan terputus: koneksi hilang',
                    next_retry_at=unixepoch()+18 WHERE id=?;
                """, arguments: [jobIDs[1]])
            try db.execute(sql: """
                UPDATE downloads SET status='completed', bytes_done=31700000 WHERE id=?;
                """, arguments: [jobIDs[2]])
        }
        return try await store.allJobs()
    }
}
