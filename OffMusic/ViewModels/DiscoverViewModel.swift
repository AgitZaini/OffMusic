import Foundation
import Observation
import ArchiveKit
import DownloadKit

/// Layar penemuan: mencari di Internet Archive dan memasukkan track ke antrian
/// unduhan.
///
/// Ini satu-satunya tempat di aplikasi yang menyentuh jaringan. Setelah
/// terunduh, track-nya tidak dibedakan sama sekali dari berkas lokal — tidak ada
/// tab "Online" terpisah, satu perpustakaan.
@MainActor
@Observable
final class DiscoverViewModel {

    private let environment: AppEnvironment

    enum Source { case archive, soundCloud }
    var source = Source.archive
    var soundCloudText = "" {
        didSet { soundCloudError = nil }
    }
    private(set) var soundCloudError: String?

    func soundCloudDestination() -> URL? {
        soundCloudError = nil
        do {
            return try SoundCloudLink.destination(for: soundCloudText)
        } catch {
            soundCloudError = error.localizedDescription
            return nil
        }
    }

    func browserUnavailable() {
        soundCloudError = "Peramban tidak dapat membuka SoundCloud."
    }

    var searchText = ""
    private(set) var results: [RemoteItem] = []
    private(set) var totalFound = 0
    private(set) var isSearching = false

    private(set) var selectedItem: RemoteItem?
    private(set) var itemTracks: [RemoteTrack] = []
    private(set) var isLoadingTracks = false

    private(set) var errorMessage: String?
    private(set) var notice: String?

    /// Preferensi kualitas untuk memilih varian berkas dalam satu item.
    var quality: QualityPreference = .balanced

    /// Track yang sudah dimasukkan ke antrian pada sesi ini, supaya tombolnya
    /// bisa langsung berubah tanpa menunggu antrian dibaca ulang.
    private(set) var queuedIDs: Set<String> = []

    private(set) var lastQuery: String?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    // MARK: - Pencarian

    func search() async {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            results = []
            totalFound = 0
            lastQuery = nil
            return
        }

        guard !isSearching else { return }
        isSearching = true
        errorMessage = nil
        notice = nil
        lastQuery = query
        defer { isSearching = false }

        do {
            let response = try await environment.musicSource.search(query: query, page: 1)
            guard !Task.isCancelled else { return }
            results = response.items
            totalFound = response.totalFound
        } catch {
            errorMessage = error.localizedDescription
            results = []
            totalFound = 0
        }
    }

    // MARK: - Isi satu item

    func openItem(_ item: RemoteItem) async {
        selectedItem = item
        itemTracks = []
        isLoadingTracks = true
        errorMessage = nil
        defer { isLoadingTracks = false }

        do {
            itemTracks = try await environment.musicSource.tracks(
                forItem: item.identifier, quality: quality
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func closeItem() {
        selectedItem = nil
        itemTracks = []
    }

    // MARK: - Mengunduh

    func enqueue(_ track: RemoteTrack) async {
        do {
            try await environment.downloads.enqueue(track, into: environment.downloadFolder)
            queuedIDs.insert(track.id)
            notice = "“\(track.title)” masuk antrian unduhan."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func enqueueAll() async {
        guard !itemTracks.isEmpty else { return }
        var failed = 0

        for track in itemTracks {
            do {
                try await environment.downloads.enqueue(track, into: environment.downloadFolder)
                queuedIDs.insert(track.id)
            } catch {
                failed += 1
            }
        }

        notice = failed == 0
            ? "\(itemTracks.count) lagu masuk antrian unduhan."
            : "\(itemTracks.count - failed) lagu masuk antrian, \(failed) gagal."
    }

    func isQueued(_ track: RemoteTrack) -> Bool {
        queuedIDs.contains(track.id)
    }

    func dismissNotice() { notice = nil }
    func dismissError() { errorMessage = nil }
}
