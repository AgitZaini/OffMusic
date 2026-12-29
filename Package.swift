// swift-tools-version: 6.0
import PackageDescription

// Target aplikasi. Paket-paket di `Packages/` tetap berdiri sendiri dan diuji
// sendiri; berkas ini hanya merakitnya menjadi aplikasi.
//
// Aturan ketergantungan searah dari CLAUDE.md:
//   App → PlayerKit, DownloadKit, ArchiveKit, LibraryKit
let package = Package(
    name: "OffMusic",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "Packages/LibraryKit"),
        .package(path: "Packages/PlayerKit"),
        .package(path: "Packages/ArchiveKit"),
        .package(path: "Packages/DownloadKit")
    ],
    targets: [
        .executableTarget(
            name: "OffMusic",
            dependencies: ["LibraryKit", "PlayerKit", "ArchiveKit", "DownloadKit"],
            path: "OffMusic",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OffMusicTests",
            dependencies: ["OffMusic", "LibraryKit"]
        )
    ]
)
