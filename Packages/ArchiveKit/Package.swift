// swift-tools-version: 6.0
import PackageDescription

// ArchiveKit sengaja tidak bergantung pada apa pun — tanpa GRDB, tanpa LibraryKit.
// Ia mengembalikan model domain murni (RemoteTrack); DownloadKit yang memetakannya
// ke baris tabel. Menambah dependensi di sini akan merusak aturan itu.
let package = Package(
    name: "ArchiveKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ArchiveKit", targets: ["ArchiveKit"])
    ],
    targets: [
        .target(
            name: "ArchiveKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Harness sementara — lihat catatan di LibraryKit/Package.swift.
        // Fixture dibaca lewat #filePath, bukan resource bundle, supaya sama
        // jalannya baik sebagai executable sekarang maupun sebagai testTarget nanti.
        // Jalankan `swift run ArchiveKitChecks`.
        .executableTarget(
            name: "ArchiveKitChecks",
            dependencies: ["ArchiveKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
