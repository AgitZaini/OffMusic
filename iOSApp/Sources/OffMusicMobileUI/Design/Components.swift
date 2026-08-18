import SwiftUI

/// Salinan komponen bersama dari `OffMusic/Design/Components.swift`, disaring
/// ke yang relevan untuk layar sentuh (tanpa `onHover`, yang tidak berarti
/// apa-apa di iOS).

/// Judul bagian, opsional dengan aksi di kanan.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.Fonts.sectionTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Spacer()
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Tombol pil, mengikuti bentuk yang sama dengan macOS.
struct PillButton: View {
    let title: String
    var systemImage: String?
    var isProminent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.sm) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 12, weight: .bold))
                }
                Text(title).font(Theme.Fonts.cardTitle)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.sm + 2)
            .background(
                Capsule().fill(isProminent ? Theme.Colors.accent : Theme.Colors.surfaceRaised)
            )
            .foregroundStyle(isProminent ? Color.white : Theme.Colors.textPrimary)
        }
        .buttonStyle(.plain)
    }
}

/// Tombol bundar untuk kendali transport (putar, jeda, lompat).
struct CircleControl: View {
    let systemImage: String
    var size: CGFloat = 34
    var isFilled = false
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isFilled {
                    Circle().fill(Theme.Colors.accent)
                } else if isActive {
                    Circle().fill(Theme.Colors.accentSoft)
                }
                Image(systemName: systemImage)
                    .font(.system(size: size * (isFilled ? 0.38 : 0.42), weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }

    private var iconColor: Color {
        if isFilled { return .white }
        return isActive ? Theme.Colors.accent : Theme.Colors.textPrimary
    }
}

/// Lencana kecil untuk menandai keadaan track, misalnya belum diunduh.
struct StatusBadge: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 9, weight: .bold))
            }
            Text(text).font(Theme.Fonts.caption)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.Colors.accentSoft))
        .foregroundStyle(Theme.Colors.accent)
    }
}

/// Bilah kemajuan yang menuruti tema.
struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Colors.textSecondary.opacity(0.18))
                Capsule()
                    .fill(Theme.Colors.accent)
                    .frame(width: geometry.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
    }
}

/// Tampilan saat sebuah daftar kosong — dengan ajakan yang jelas, bukan layar
/// kosong yang membingungkan.
struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.Colors.accent.opacity(0.65))
            Text(title)
                .font(Theme.Fonts.sectionTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(message)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if let actionTitle, let action {
                PillButton(title: actionTitle, action: action)
                    .padding(.top, Theme.Spacing.xs)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.Spacing.xl)
    }
}

// MARK: - Xcode Previews
//
// Komponen di file ini tidak butuh `@Environment` atau database — cocok jadi
// titik awal belajar canvas preview Xcode, karena hasilnya langsung render
// tanpa perlu AppEnvironment sama sekali. Buka file ini di Xcode, lalu
// Editor > Canvas (atau ⌥⌘Return) untuk menampilkannya.

#Preview("PillButton") {
    VStack(spacing: Theme.Spacing.md) {
        PillButton(title: "Putar", systemImage: "play.fill") {}
        PillButton(title: "Acak", systemImage: "shuffle", isProminent: false) {}
    }
    .padding()
    .background(Theme.Colors.canvas)
}

#Preview("CircleControl") {
    HStack(spacing: Theme.Spacing.lg) {
        CircleControl(systemImage: "play.fill", size: 64, isFilled: true) {}
        CircleControl(systemImage: "shuffle", isActive: true) {}
        CircleControl(systemImage: "forward.fill") {}
    }
    .padding()
    .background(Theme.Colors.canvas)
}

#Preview("StatusBadge") {
    StatusBadge(text: "Belum diunduh", systemImage: "arrow.down.circle")
        .padding()
        .background(Theme.Colors.canvas)
}

#Preview("EmptyStateView") {
    EmptyStateView(
        icon: "folder.badge.plus",
        title: "Perpustakaan masih kosong",
        message: "Tambahkan folder musik dari disk, lalu OffMusic akan memindai dan membaca tag-nya.",
        actionTitle: "Tambah folder musik",
        action: {}
    )
    .background(Theme.Colors.canvas)
}
