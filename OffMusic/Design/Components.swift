import SwiftUI
import LibraryKit

/// Sampul album. Memuat dari path berkas di disk — kolom `albums.artwork_path`
/// menunjuk ke cache, bukan menyimpan gambarnya di database.
struct ArtworkView: View {
    let path: String?
    var cornerRadius: CGFloat = Theme.Radius.tile

    var body: some View {
        Group {
            if let image = ArtworkLoader.shared.image(at: path) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                placeholder
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            Theme.Colors.artworkPlaceholder
            Image(systemName: "music.note")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.Colors.textSecondary.opacity(0.7))
        }
    }
}

/// Cache gambar di memori.
///
/// Tanpa ini, `Image(contentsOfFile:)` membaca ulang dari disk setiap kali
/// SwiftUI menggambar ulang — dan grid album menggambar ulang setiap kali
/// digulir, yang membuat perpustakaan besar tersendat.
final class ArtworkLoader: @unchecked Sendable {
    static let shared = ArtworkLoader()

    private let cache = NSCache<NSString, NSImage>()
    private let lock = NSLock()

    private init() {
        cache.countLimit = 400
    }

    func image(at path: String?) -> NSImage? {
        guard let path else { return nil }
        let key = path as NSString

        if let cached = lock.withLock({ cache.object(forKey: key) }) { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        lock.withLock { cache.setObject(image, forKey: key) }
        return image
    }
}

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

/// Tombol pil, mengikuti bentuk "Get Started" di referensi.
struct PillButton: View {
    let title: String
    var systemImage: String?
    var isProminent = true
    let action: () -> Void

    @State private var isHovering = false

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
            .scaleEffect(isHovering ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

/// Tombol bundar untuk kendali transport.
struct CircleControl: View {
    let systemImage: String
    var size: CGFloat = 34
    var isFilled = false
    var isActive = false
    var help: String = ""
    let action: () -> Void

    @State private var isHovering = false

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
            .scaleEffect(isHovering ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    private var iconColor: Color {
        if isFilled { return .white }
        return isActive ? Theme.Colors.accent : Theme.Colors.textPrimary
    }
}

/// Pengatur volume.
///
/// Ditulis sendiri alih-alih memakai `Slider` bawaan: kontrol AppKit membawa
/// gayanya sendiri yang tidak menuruti warna aksen aplikasi, dan tampil mencolok
/// di antara komponen lain yang serba membulat.
struct VolumeSlider: View {
    @Binding var value: Double
    var width: CGFloat = 84

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Colors.textSecondary.opacity(0.22))
                    .frame(height: 4)
                Capsule()
                    .fill(Theme.Colors.accent)
                    .frame(width: geometry.size.width * fraction, height: 4)
            }
            .frame(height: geometry.size.height, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    value = min(1, max(0, drag.location.x / geometry.size.width))
                }
            )
        }
        .frame(width: width, height: 14)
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
