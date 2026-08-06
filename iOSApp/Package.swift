// swift-tools-version: 6.0
import PackageDescription

// Target aplikasi iOS — percobaan langkah 4 dari porting iOS, terpisah dari
// Package.swift di akar (yang menargetkan macOS saja). Memakai paket yang
// sama persis dengan aplikasi macOS; keduanya sudah dibuktikan lintas-platform
// sejak spike iOS.
//
// ponytail: dua target aplikasi terpisah (App macOS, OffMusicMobile iOS),
// bukan satu paket "AppCore" bersama untuk ViewModel + AppEnvironment.
// Sebagian besar ViewModel memang diduplikasi apa adanya ke sini — tapi
// menyatukannya berarti mengubah struktur impor aplikasi macOS yang sudah
// jalan dan teruji, demi mengurangi duplikasi beberapa ratus baris kode
// glue yang sederhana. Upgrade ke paket bersama kalau iOS jadi target yang
// benar-benar dipelihara paralel dengan macOS, bukan sekadar dicoba di
// simulator.
let package = Package(
    name: "OffMusicMobile",
    platforms: [.iOS(.v17)],
    dependencies: [
        .package(path: "../Packages/LibraryKit"),
        .package(path: "../Packages/PlayerKit"),
        .package(path: "../Packages/ArchiveKit"),
        .package(path: "../Packages/DownloadKit")
    ],
    targets: [
        .executableTarget(
            name: "OffMusicMobile",
            dependencies: ["LibraryKit", "PlayerKit", "ArchiveKit", "DownloadKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
