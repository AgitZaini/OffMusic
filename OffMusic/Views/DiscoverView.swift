import SwiftUI
import ArchiveKit

/// Mencari musik berlisensi terbuka di Internet Archive.
struct DiscoverView: View {

    @Environment(DiscoverViewModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            header
            searchBar

            if model.isSearching {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.results.isEmpty {
                EmptyStateView(
                    icon: "globe",
                    title: "Cari musik berlisensi terbuka",
                    message: "Internet Archive menyimpan rekaman konser, rilisan netlabel, dan piringan hitam lama. Setelah diunduh, lagunya masuk ke perpustakaan yang sama dengan musik lokalmu."
                )
            } else {
                resultList
            }
        }
        .padding(Theme.Spacing.lg)
        .background(Theme.Colors.canvas)
        .sheet(item: Binding(
            get: { model.selectedItem },
            set: { if $0 == nil { model.closeItem() } }
        )) { item in
            ArchiveItemSheet(item: item)
        }
        .overlay(alignment: .bottom) { noticeBar }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Temukan")
                .font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)

            if model.totalFound > 0 {
                Text("\(model.totalFound) item ditemukan")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            } else {
                Text("Musik berlisensi terbuka dari Internet Archive")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }

    private var searchBar: some View {
        @Bindable var model = model

        return HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textSecondary)

                TextField("Nama artis, album, atau koleksi", text: $model.searchText)
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .onSubmit { Task { await model.search() } }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm + 2)
            .background(Theme.Colors.surfaceRaised, in: Capsule())

            Picker("", selection: $model.quality) {
                Text("Lossless").tag(QualityPreference.lossless)
                Text("Seimbang").tag(QualityPreference.balanced)
                Text("Terkecil").tag(QualityPreference.smallest)
            }
            .labelsHidden()
            .frame(width: 130)
            .help("Varian berkas yang dipilih dari tiap item")

            PillButton(title: "Cari", systemImage: "arrow.right") {
                Task { await model.search() }
            }
        }
    }

    private var resultList: some View {
        ScrollView {
            LazyVStack(spacing: Theme.Spacing.sm) {
                ForEach(model.results) { item in
                    ArchiveItemRow(item: item)
                        .onTapGesture { Task { await model.openItem(item) } }
                }
            }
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
            .padding(.bottom, Theme.Spacing.sm)
        }
    }
}

/// Satu item hasil pencarian.
struct ArchiveItemRow: View {
    let item: RemoteItem

    @State private var isHovering = false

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
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .fill(isHovering ? Theme.Colors.surfaceRaised : Theme.Colors.surface)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// Lencana lisensi.
///
/// Ditampilkan menonjol dan bukan disembunyikan di balik menu: pengguna berhak
/// tahu syarat pemakaian sebuah berkas **sebelum** mengunduhnya, bukan sesudah.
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
        .help(helpText)
    }

    private var icon: String {
        switch license.code {
        case "publicdomain", "CC0-1.0": "checkmark.seal"
        case "unknown":                 "questionmark.circle"
        case "etree-taper":             "person.wave.2"
        default:                        "creativecommons.logo"
        }
    }

    private var helpText: String {
        switch license.code {
        case "etree-taper":
            return "Rekaman konser di bawah kebijakan izin taper, bukan Creative Commons. Boleh diunduh dan didengarkan, tapi jangan diasumsikan boleh diredistribusi."
        case "unknown":
            return "Item ini tidak menyebutkan lisensinya. Diperlakukan sebagai wajib atribusi — anggapan paling aman."
        case "publicdomain", "CC0-1.0":
            return "Domain publik. Tidak mewajibkan atribusi."
        default:
            return license.requiresAttribution
                ? "Lisensi ini mewajibkan atribusi. Kredit artis akan ikut tersimpan dan ditampilkan."
                : "Tidak mewajibkan atribusi."
        }
    }
}

/// Isi satu item Internet Archive, dengan tombol unduh per lagu.
struct ArchiveItemSheet: View {

    let item: RemoteItem

    @Environment(DiscoverViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(Theme.Colors.separator)

            if model.isLoadingTracks {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.itemTracks.isEmpty {
                EmptyStateView(
                    icon: "waveform.slash",
                    title: "Tidak ada berkas audio",
                    message: model.errorMessage ?? "Item ini tidak memuat berkas audio yang bisa diunduh."
                )
            } else {
                trackList
            }
        }
        .frame(width: 640, height: 560)
        .background(Theme.Colors.canvas)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(item.title)
                        .font(Theme.Fonts.screenTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(2)

                    Text(item.creator ?? "Artis tidak diketahui")
                        .font(Theme.Fonts.sectionTitle)
                        .foregroundStyle(Theme.Colors.accent)
                }

                Spacer()

                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: Theme.Spacing.sm) {
                LicenseBadge(license: item.license)

                if !model.itemTracks.isEmpty {
                    Text("\(model.itemTracks.count) lagu")
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }

                if let url = item.detailURL {
                    Link(destination: url) {
                        Label("Lihat di archive.org", systemImage: "arrow.up.right.square")
                            .font(Theme.Fonts.caption)
                    }
                    .foregroundStyle(Theme.Colors.accent)
                }

                Spacer()

                if !model.itemTracks.isEmpty {
                    PillButton(title: "Unduh semua", systemImage: "arrow.down") {
                        Task { await model.enqueueAll() }
                    }
                }
            }

            if item.license.requiresAttribution {
                Text("Lisensi ini mewajibkan atribusi. Kredit artis dan tautan sumber akan tersimpan bersama lagunya.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .padding(Theme.Spacing.lg)
    }

    private var trackList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(model.itemTracks) { track in
                    RemoteTrackRow(track: track, isQueued: model.isQueued(track)) {
                        Task { await model.enqueue(track) }
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
    }
}

struct RemoteTrackRow: View {
    let track: RemoteTrack
    let isQueued: Bool
    let onDownload: () -> Void

    @State private var isHovering = false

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
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.Colors.accent)
                }
                .buttonStyle(.plain)
                .help("Masukkan ke antrian unduhan")
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(isHovering ? Theme.Colors.surfaceRaised : .clear)
        )
        .onHover { isHovering = $0 }
    }
}
