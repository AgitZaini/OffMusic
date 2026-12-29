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
    products: [
        // Dipakai target aplikasi di Device/OffMusicDevice.xcodeproj — binari
        // paket ini tidak bisa ditandatangani untuk iPhone fisik.
        .library(name: "OffMusicMobileUI", targets: ["OffMusicMobileUI"])
    ],
    dependencies: [
        .package(path: "../Packages/LibraryKit"),
        .package(path: "../Packages/PlayerKit"),
        .package(path: "../Packages/ArchiveKit"),
        .package(path: "../Packages/DownloadKit")
    ],
    targets: [
        // Semua Views/ViewModels/Design/AppEnvironment tinggal di sini, bukan
        // di target executable — Xcode Previews butuh target yang bisa
        // dikompilasi sebagai dynamic library (untuk suntik-ulang tiap
        // disimpan), dan `.executableTarget` tidak bisa itu sama sekali,
        // apapun build setting-nya. Target biasa (`.target`) bisa.
        .target(
            name: "OffMusicMobileUI",
            dependencies: ["LibraryKit", "PlayerKit", "ArchiveKit", "DownloadKit"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Sengaja ditinggal setipis mungkin — cuma `@main` — supaya semua
        // kode yang mau di-preview ada di target library di atas.
        .executableTarget(
            name: "OffMusicMobile",
            dependencies: ["OffMusicMobileUI"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
