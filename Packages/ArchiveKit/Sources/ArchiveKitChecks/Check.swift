import Foundation

// ---------------------------------------------------------------------------
// Harness uji sementara.
//
// macOS + Command Line Tools tanpa Xcode TIDAK menyediakan framework test apa
// pun: XCTest ikut Xcode, dan swift-testing juga. Jadi `swift test` belum bisa
// dipakai di mesin ini sampai Xcode terpasang.
//
// File ini isinya cukup untuk menjalankan pemeriksaan dan keluar dengan status
// bukan-nol saat ada yang gagal — cukup untuk CI dan untuk dipakai sekarang.
// Begitu Xcode ada, pindahkan isi *Checks.swift ke Tests/ sebagai XCTestCase
// (atau swift-testing) dan hapus seluruh target Checks.
// ---------------------------------------------------------------------------

struct CheckFailure: Error {
    let message: String
}

/// Mengumpulkan hasil supaya satu kegagalan tidak menyembunyikan sisanya.
final class CheckRunner {
    private var passed = 0
    private var failures: [String] = []

    func check(_ name: String, _ body: () throws -> Void) {
        do {
            try body()
            passed += 1
            print("  ok   \(name)")
        } catch let error as CheckFailure {
            failures.append("\(name): \(error.message)")
            print("  GAGAL \(name)\n         \(error.message)")
        } catch {
            failures.append("\(name): \(error)")
            print("  ERROR \(name)\n         \(error)")
        }
    }

    /// Mencetak ringkasan lalu keluar. Status bukan-nol kalau ada yang gagal.
    func finish(suite: String) -> Never {
        print("\n\(suite): \(passed) lulus, \(failures.count) gagal")
        if failures.isEmpty {
            exit(0)
        }
        for f in failures {
            print("  - \(f)")
        }
        exit(1)
    }
}

func expect(
    _ condition: Bool,
    _ message: @autoclosure () -> String
) throws {
    if !condition {
        throw CheckFailure(message: message())
    }
}

func expectEqual<T: Equatable>(
    _ actual: T,
    _ expected: T,
    _ message: @autoclosure () -> String = ""
) throws {
    if actual != expected {
        let extra = message().isEmpty ? "" : " — \(message())"
        throw CheckFailure(message: "dapat \(actual), harusnya \(expected)\(extra)")
    }
}
