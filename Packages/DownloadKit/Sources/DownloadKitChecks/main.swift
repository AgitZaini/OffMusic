import Foundation
import DownloadKit

let runner = CheckRunner()
print("DownloadKitChecks")

// Pemeriksaan menyusul bersama kode DownloadKit.

runner.finish(suite: "DownloadKitChecks")
