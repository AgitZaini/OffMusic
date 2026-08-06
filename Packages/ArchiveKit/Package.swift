// swift-tools-version: 6.0
import PackageDescription

// ArchiveKit sengaja tidak bergantung pada apa pun — tanpa GRDB, tanpa LibraryKit.
// Ia mengembalikan model domain murni (RemoteTrack); DownloadKit yang memetakannya
// ke baris tabel. Menambah dependensi di sini akan merusak aturan itu.
let package = Package(
    name: "ArchiveKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "ArchiveKit", targets: ["ArchiveKit"])
    ],
    targets: [
        .target(
            name: "ArchiveKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ArchiveKitTests",
            dependencies: ["ArchiveKit"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
