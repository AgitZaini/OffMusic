import SwiftUI
import LibraryKit

/// Sampul album. Memuat dari path berkas di disk — kolom `albums.artwork_path`
/// menunjuk ke cache, bukan menyimpan gambarnya di database.
struct ArtworkView: View {
    let path: String?
    var albumID: Int64?
    var cornerRadius: CGFloat = Theme.Radius.tile

    var body: some View {
        Theme.Colors.artworkPlaceholder.overlay {
            if let image = ArtworkLoader.shared.image(at: path) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let albumID {
                CoverIllustration(id: albumID)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.Colors.separator, lineWidth: 1)
        }
        .accessibilityHidden(true)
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

/// Tombol pil untuk aksi utama dan sekunder.
struct PillButton: View {
    let title: String
    var systemImage: String?
    var isProminent = true
    var onBanner = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.sm) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 12, weight: .bold))
                }
                Text(title).font(Theme.Fonts.body.weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, Theme.Spacing.md)
            .frame(height: 36)
            .background(fill, in: Capsule())
            .foregroundStyle(onBanner ? (isProminent ? Theme.ink : .white)
                              : (isProminent ? .white : Theme.Colors.textPrimary))
            .scaleEffect(isHovering ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }

    private var fill: Color {
        if onBanner { return isProminent ? .white : .white.opacity(0.18) }
        return isProminent ? Theme.violet : Theme.Colors.surfaceRaised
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
                    Circle().fill(Theme.violet)
                        .shadow(color: Theme.violet.opacity(0.22), radius: 6, y: 3)
                } else if isActive {
                    Circle().fill(Theme.Colors.accentSoft)
                }
                Image(systemName: systemImage)
                    .font(.system(size: size * (isFilled ? 0.38 : 0.42), weight: .semibold))
                    .foregroundStyle(iconColor)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .scaleEffect(isHovering ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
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
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(Theme.Colors.accent)
                .frame(width: 80, height: 80)
                .background(Theme.Colors.surfaceRaised, in: Circle())
                .shadow(color: Theme.violet.opacity(0.1), radius: 14, y: 6)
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
