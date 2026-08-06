// swift-tools-version: 6.0
import PackageDescription

// DownloadKit → LibraryKit + ArchiveKit. Di sinilah RemoteTrack milik ArchiveKit
// dipetakan menjadi baris tabel — pemetaan itu tidak boleh bocor ke ArchiveKit.
let package = Package(
    name: "DownloadKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "DownloadKit", targets: ["DownloadKit"])
    ],
    dependencies: [
        .package(path: "../LibraryKit"),
        .package(path: "../ArchiveKit")
    ],
    targets: [
        .target(
            name: "DownloadKit",
            dependencies: ["LibraryKit", "ArchiveKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "DownloadKitTests",
            dependencies: ["DownloadKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
