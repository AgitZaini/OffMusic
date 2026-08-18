import SwiftUI
import ArchiveKit

/// Mencari musik berlisensi terbuka di Internet Archive — padanan
/// `DiscoverView` macOS.
struct DiscoverView: View {

    @Environment(DiscoverViewModel.self) private var model

    var body: some View {
        @Bindable var model = model

        NavigationStack {
            Group {
                if model.isSearching {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.results.isEmpty {
                    EmptyStateView(
                        icon: "globe",
                        title: "Cari musik berlisensi terbuka",
                        message: "Internet Archive menyimpan rekaman konser, rilisan netlabel, dan piringan hitam lama. Setelah diunduh, lagunya masuk ke perpustakaan yang sama dengan musik lokalmu."
                    )
                } else {
                    List {
                        if model.totalFound > 0 {
                            Text("\(model.totalFound) item ditemukan")
                                .font(Theme.Fonts.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                        ForEach(model.results) { item in
                            Button {
                                Task { await model.openItem(item) }
                            } label: {
                                ArchiveItemRow(item: item)
                            }
                            .buttonStyle(.plain)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle("Temukan")
            .searchable(text: $model.searchText, prompt: "Nama artis, album, atau koleksi")
            .onSubmit(of: .search) {
                Task { await model.search() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Kualitas", selection: $model.quality) {
                            Text("Lossless").tag(QualityPreference.lossless)
                            Text("Seimbang").tag(QualityPreference.balanced)
                            Text("Terkecil").tag(QualityPreference.smallest)
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .sheet(item: Binding(
                get: { model.selectedItem },
                set: { if $0 == nil { model.closeItem() } }
            )) { item in
                ArchiveItemSheet(item: item)
            }
            .overlay(alignment: .bottom) { noticeBar }
        }
    }

    @ViewBuilder
    private var noticeBar: some View {
        if let notice = model.notice {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "arrow.down.circle.fill")
                Text(notice).font(Theme.Fonts.caption)
                Spacer()
                Button { model.dismissNotice() } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Theme.Colors.accent)
            .padding(Theme.Spacing.sm + 2)
            .background(Theme.Colors.accentSoft, in: Capsule())
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.sm)
        } else if let error = model.errorMessage {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(error).font(Theme.Fonts.caption).lineLimit(2)
                Spacer()
                Button { model.dismissError() } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Theme.Colors.accent)
            .padding(Theme.Spacing.sm + 2)
            .background(Theme.Colors.accentSoft, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.bottom, Theme.Spacing.sm)
        }
    }
}

/// Satu item hasil pencarian.
struct ArchiveItemRow: View {
    let item: RemoteItem

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)

                HStack(spacing: Theme.Spacing.sm) {
                    Text(item.creator ?? "Artis tidak diketahui")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)

                    if let year = item.year {
                        Text(String(year))
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
            }

            Spacer(minLength: Theme.Spacing.sm)

            LicenseBadge(license: item.license)

            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(Theme.Spacing.md)
        .cardSurface(radius: Theme.Radius.tile)
    }
}

/// Lencana lisensi — ditampilkan menonjol karena pengguna berhak tahu syarat
/// pemakaian sebuah berkas **sebelum** mengunduhnya, bukan sesudah.
struct LicenseBadge: View {
    let license: License

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
            Text(license.code)
                .font(Theme.Fonts.caption)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.Colors.accentSoft))
        .foregroundStyle(Theme.Colors.accent)
    }

    private var icon: String {
        switch license.code {
        case "publicdomain", "CC0-1.0": "checkmark.seal"
        case "unknown":                 "questionmark.circle"
        case "etree-taper":             "person.wave.2"
        default:                        "creativecommons.logo"
        }
    }
}

/// Isi satu item Internet Archive, dengan tombol unduh per lagu.
struct ArchiveItemSheet: View {

    let item: RemoteItem

    @Environment(DiscoverViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.isLoadingTracks {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.itemTracks.isEmpty {
                    EmptyStateView(
                        icon: "waveform.slash",
                        title: "Tidak ada berkas audio",
                        message: model.errorMessage ?? "Item ini tidak memuat berkas audio yang bisa diunduh."
                    )
                } else {
                    List {
                        Section {
                            header
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))

                        ForEach(model.itemTracks) { track in
                            RemoteTrackRow(track: track, isQueued: model.isQueued(track)) {
                                Task { await model.enqueue(track) }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.Colors.canvas)
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                if !model.itemTracks.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Unduh semua") {
                            Task { await model.enqueueAll() }
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(item.creator ?? "Artis tidak diketahui")
                .font(Theme.Fonts.sectionTitle)
                .foregroundStyle(Theme.Colors.accent)

            HStack(spacing: Theme.Spacing.sm) {
                LicenseBadge(license: item.license)

                if !model.itemTracks.isEmpty {
                    Text("\(model.itemTracks.count) lagu")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }

            if let url = item.detailURL {
                Link(destination: url) {
                    Label("Lihat di archive.org", systemImage: "arrow.up.right.square")
                        .font(Theme.Fonts.caption)
                }
                .foregroundStyle(Theme.Colors.accent)
            }

            if item.license.requiresAttribution {
                Text("Lisensi ini mewajibkan atribusi. Kredit artis dan tautan sumber akan tersimpan bersama lagunya.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}

struct RemoteTrackRow: View {
    let track: RemoteTrack
    let isQueued: Bool
    let onDownload: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(track.trackNo.map { String(format: "%02d", $0) } ?? "—")
                .font(Theme.Fonts.monoTime)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(Theme.Fonts.cardTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)

                HStack(spacing: Theme.Spacing.xs) {
                    if let format = track.format {
                        Text(format)
                    }
                    if let size = track.sizeBytes {
                        Text(ByteCountFormatter.string(
                            fromByteCount: Int64(size), countStyle: .file
                        ))
                    }
                }
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            }

            Spacer(minLength: Theme.Spacing.sm)

            if let duration = track.durationMS {
                Text(TimeFormat.string(milliseconds: duration))
                    .font(Theme.Fonts.monoTime)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            if isQueued {
                StatusBadge(text: "Di antrian", systemImage: "checkmark")
            } else {
                Button(action: onDownload) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm + 2)
        .padding(.vertical, Theme.Spacing.sm)
    }
}
