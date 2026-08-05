import SwiftUI
import AppKit
import LibraryKit
import PlayerKit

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
