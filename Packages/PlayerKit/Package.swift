// swift-tools-version: 6.0
import PackageDescription

// PlayerKit → LibraryKit. Tidak boleh menyentuh ArchiveKit atau DownloadKit:
// pemutar tidak peduli asal sebuah track.
let package = Package(
    name: "PlayerKit",
    platforms: [.macOS(.v14)],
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
        // Harness sementara — lihat catatan di LibraryKit/Package.swift.
        .executableTarget(
            name: "PlayerKitChecks",
            dependencies: ["PlayerKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
