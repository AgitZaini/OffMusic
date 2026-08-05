// swift-tools-version: 6.0
import PackageDescription

// LibraryKit hanya boleh bergantung pada GRDB.
let package = Package(
    name: "LibraryKit",
    platforms: [.macOS(.v14)],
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
        // Harness sementara: macOS + Command Line Tools tanpa Xcode tidak
        // menyediakan XCTest maupun swift-testing, jadi `swift test` belum bisa
        // dipakai. Jalankan `swift run LibraryKitChecks`.
        // Pindahkan ke .testTarget begitu Xcode terpasang.
        .executableTarget(
            name: "LibraryKitChecks",
            dependencies: [
                "LibraryKit",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
