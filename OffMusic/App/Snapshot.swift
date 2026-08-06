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
/// **Batasnya:** `ImageRenderer` tidak merender isi `ScrollView` maupun wadah
/// `Lazy…`, karena keduanya baru membuat selnya saat ada viewport nyata. Wadah
/// itu tetap dipakai di aplikasi sungguhan — perpustakaan 50.000 track wajib
/// virtualized — jadi potret di bawah menyusun ulang isinya dengan tumpukan
/// biasa memakai komponen baris dan kotak yang sama persis. Yang diverifikasi di
/// sini komponen dan temanya, bukan perilaku menggulirnya.
@MainActor
enum Snapshot {

    static func run(outputDirectory: String) async {
        let directory = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let environment = AppEnvironment()
        await environment.start()

        let libraryModel = LibraryViewModel(environment: environment)
        let playerModel = PlayerViewModel(player: environment.player)
        let playlistModel = PlaylistViewModel(environment: environment)
        playerModel.start()

        await libraryModel.load()

        if let first = libraryModel.albums.first {
            await libraryModel.selectAlbum(first.id)
            await playerModel.play(tracks: libraryModel.albumTracks, startingAt: 0)
            // Keadaan pemutaran sampai lewat AsyncStream; beri waktu sebentar
            // supaya potretnya tidak menangkap keadaan sebelum lagu mulai.
            try? await Task.sleep(for: .milliseconds(400))
        }

        func write(_ name: String, size: CGSize, @ViewBuilder _ content: () -> some View) {
            let view = content()
                .environment(libraryModel)
                .environment(playerModel)
                .environment(playlistModel)
                .frame(width: size.width, height: size.height)
                .background(Theme.Colors.canvas)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 2

            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                print("gagal merender \(name)")
                return
            }
            try? png.write(to: directory.appendingPathComponent("\(name).png"))
            print("ditulis: \(name).png")
        }

        let albums = libraryModel.albums
        let tracks = libraryModel.albumTracks

        write("01-perpustakaan", size: CGSize(width: 1000, height: 660)) {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    SnapshotSidebar()
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text("Perpustakaan")
                                .font(Theme.Fonts.screenTitle)
                                .foregroundStyle(Theme.Colors.textPrimary)
                            Text("\(albums.count) album · \(albums.reduce(0) { $0 + $1.trackCount }) lagu")
                                .font(Theme.Fonts.body)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                        HStack(alignment: .top, spacing: Theme.Spacing.lg) {
                            ForEach(albums.prefix(4)) { AlbumTile(album: $0).frame(width: 178) }
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(Theme.Spacing.lg)
                }
                MiniPlayerBar(isNowPlayingOpen: .constant(false))
            }
        }

        write("02-sedang-diputar", size: CGSize(width: 340, height: 680)) {
            NowPlayingPanel(onClose: {})
        }

        if let album = libraryModel.selectedAlbum {
            write("03-detail-album", size: CGSize(width: 620, height: 540)) {
                VStack(spacing: 0) {
                    AlbumDetailHeader(album: album, onPlay: {}, onShuffle: {}, onClose: {})
                    Divider().overlay(Theme.Colors.separator)
                    VStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            TrackRow(
                                track: track,
                                index: track.trackNo ?? index + 1,
                                isCurrent: playerModel.currentTrack?.id == track.id
                            ) {}
                        }
                        Spacer()
                    }
                    .padding(Theme.Spacing.md)
                }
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
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Temukan")
                        .font(Theme.Fonts.screenTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    Text("18.432 item ditemukan")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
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

        write("04-kosong", size: CGSize(width: 620, height: 400)) {
            EmptyStateView(
                icon: "folder.badge.plus",
                title: "Perpustakaan masih kosong",
                message: "Tambahkan folder musik dari disk, lalu OffMusic akan memindai dan membaca tag-nya.",
                actionTitle: "Tambah folder musik",
                action: {}
            )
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

/// Tiruan sidebar untuk potret — sidebar sungguhan hidup di dalam
/// `NavigationSplitView`, yang tidak bisa dirender di luar jendela.
private struct SnapshotSidebar: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("OffMusic")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                Text("Cari di perpustakaan").lineLimit(1)
                    .font(Theme.Fonts.body)
                Spacer()
            }
            .foregroundStyle(Theme.Colors.textSecondary)
            .padding(.horizontal, Theme.Spacing.sm + 2)
            .padding(.vertical, Theme.Spacing.sm)
            .background(Theme.Colors.surfaceRaised, in: Capsule())

            ForEach(Array(RootView.Section.allCases.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: item.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 20)
                    Text(item.title).font(Theme.Fonts.cardTitle)
                    Spacer()
                }
                .padding(.horizontal, Theme.Spacing.sm + 2)
                .padding(.vertical, Theme.Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .fill(index == 0 ? Theme.Colors.accentSoft : .clear)
                )
                .foregroundStyle(index == 0 ? Theme.Colors.accent : Theme.Colors.textSecondary)
            }

            Spacer()

            Label("Tambah folder musik", systemImage: "folder.badge.plus")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.accent)
        }
        .padding(Theme.Spacing.md)
        .frame(width: 216)
    }
}
