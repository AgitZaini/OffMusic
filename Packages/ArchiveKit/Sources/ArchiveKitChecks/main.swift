import Foundation
import ArchiveKit

let runner = CheckRunner()
print("ArchiveKitChecks")

// Pemeriksaan menyusul bersama kode ArchiveKit.

runner.finish(suite: "ArchiveKitChecks")
