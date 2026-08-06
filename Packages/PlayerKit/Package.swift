// swift-tools-version: 6.0
import PackageDescription

// PlayerKit → LibraryKit. Tidak boleh menyentuh ArchiveKit atau DownloadKit:
// pemutar tidak peduli asal sebuah track.
let package = Package(
    name: "PlayerKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "PlayerKit", targets: ["PlayerKit"])
    ],
    dependencies: [
        .package(path: "../LibraryKit")
    ],
    targets: [
        .target(
            name: "PlayerKit",
            dependencies: ["LibraryKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "PlayerKitTests",
            dependencies: ["PlayerKit"],
            // Dua sample rate berbeda: 44,1 kHz untuk jalur gapless, dan
            // 48 kHz untuk membuktikan batasnya.
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
