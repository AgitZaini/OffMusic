import SwiftUI

struct DiscoverHeader: View {
    @Environment(DiscoverViewModel.self) private var model

    var body: some View {
        HStack {
            Text("Temukan").font(Theme.Fonts.screenTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            HStack(spacing: 2) {
                source(.archive, "Internet Archive", "building.columns")
                source(.soundCloud, "SoundCloud", "cloud")
            }
            .padding(4)
            .background(Theme.Colors.surface, in: Capsule())
        }
    }

    private func source(_ item: DiscoverViewModel.Source, _ name: String, _ icon: String) -> some View {
        let selected = model.source == item
        return Button { model.source = item } label: {
            Label(name, systemImage: icon)
                .font(Theme.Fonts.body.weight(.semibold))
                .foregroundStyle(selected ? .white : Theme.Colors.textSecondary)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(selected ? Theme.violet : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SoundCloudView: View {
    @Environment(DiscoverViewModel.self) private var model
    @Environment(LibraryViewModel.self) private var library
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Cari di SoundCloud")
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                Text("Masuk di peramban, lalu pilih **Download file** jika tersedia di halaman lagu.")
                    .font(Theme.Fonts.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 278, alignment: .leading)
            }
            .foregroundStyle(.white)
            .padding(28)
            .frame(maxWidth: .infinity, minHeight: 142, alignment: .leading)
            .background { RecordBanner() }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: Theme.Spacing.sm) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.Colors.textSecondary)
                        TextField("Judul, artis, atau tautan SoundCloud", text: $model.soundCloudText)
                            .textFieldStyle(.plain)
                            .onSubmit(openSoundCloud)
                    }
                    .font(Theme.Fonts.body)
                    .padding(.horizontal, Theme.Spacing.md)
                    .frame(height: 38)
                    .background(Theme.Colors.surfaceRaised, in: Capsule())
                    PillButton(title: "Buka SoundCloud", systemImage: "arrow.up.right", action: openSoundCloud)
                }
                if let message = model.soundCloudError {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.accent)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Theme.Colors.accent)
                        .frame(width: 46, height: 46)
                        .background(Theme.Colors.surfaceRaised, in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sudah mengunduh lagu?").font(Theme.Fonts.sectionTitle)
                        Text("Pilih berkas audio untuk disalin ke OffMusic. Hasilnya muncul di Semua Lagu.")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if library.isImporting || library.isScanning {
                        ProgressView().controlSize(.small)
                        Text(library.isImporting ? "Mengimpor…" : "Memindai…").font(Theme.Fonts.body)
                    } else {
                        PillButton(title: "Impor berkas", systemImage: "plus") {
                            Task { await library.importAudio() }
                        }
                        .fixedSize()
                    }
                }
                if let summary = library.importSummary {
                    Divider()
                    Text(summary).font(Theme.Fonts.body).textSelection(.enabled)
                }
            }
            .padding(20)
            .cardSurface()
        }
        .foregroundStyle(Theme.Colors.textPrimary)
    }

    private func openSoundCloud() {
        guard let url = model.soundCloudDestination() else { return }
        openURL(url) { accepted in
            if !accepted { model.browserUnavailable() }
        }
    }
}
