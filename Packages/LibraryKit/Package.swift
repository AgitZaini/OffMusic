// swift-tools-version: 6.0
import PackageDescription

// LibraryKit hanya boleh bergantung pada GRDB.
let package = Package(
    name: "LibraryKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "LibraryKit", targets: ["LibraryKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "LibraryKit",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "LibraryKitTests",
            dependencies: [
                "LibraryKit",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            // Berkas audio sungguhan: FLAC ber-Vorbis-comment, MP3 ber-ID3v2,
            // dan dua berkas rusak. Menguji pembacaan tag dengan mock tidak ada
            // gunanya — yang diuji justru perilaku AVFoundation.
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
