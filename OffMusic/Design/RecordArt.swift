import SwiftUI

/// Piringan di kepala perpustakaan. Alur dan pantulan digambar sekali pada
/// ukuran tampilnya, termasuk saat lebar jendela berubah.
struct RecordBanner: View {
    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let width = geometry.size.width
            LinearGradient(
                colors: [Theme.ink, Theme.violet, Theme.lilac],
                startPoint: .leading, endPoint: .trailing
            )
            .overlay {
                Canvas { context, _ in
                    for i in 0..<32 {
                        let offset = CGFloat(i) * height / 32
                        var wave = Path()
                        wave.move(to: CGPoint(x: width * 0.25, y: height + offset))
                        wave.addCurve(
                            to: CGPoint(x: width, y: offset * 1.6 - height * 0.4),
                            control1: CGPoint(x: width * 0.58, y: height * 1.35 - offset * 1.4),
                            control2: CGPoint(x: width * 0.67, y: -height * 0.65 + offset)
                        )
                        context.stroke(wave, with: .linearGradient(
                            Gradient(colors: [.clear, .white.opacity(0.22)]),
                            startPoint: CGPoint(x: width * 0.49, y: 0),
                            endPoint: CGPoint(x: width * 0.74, y: 0)
                        ), lineWidth: 0.7)
                    }
                }
            }
            .overlay(alignment: .trailing) {
                Vinyl()
                    .frame(width: height * 1.56, height: height * 1.56)
                    .shadow(color: .black.opacity(0.4), radius: 14, x: -6, y: 12)
                    .offset(x: max(height * 0.18, height * 1.56 - width * 0.41), y: height * 0.12)
            }
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

struct Vinyl: View {
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(
                colors: [Theme.ink, .black, Theme.ink, Theme.lilac.opacity(0.4), Theme.ink,
                         .black, Theme.ink, Theme.lilac.opacity(0.45), Theme.ink],
                center: .center, angle: .degrees(25)
            ))
            .background(.black, in: Circle())

            Canvas { context, size in
                for i in 0..<40 {
                    let inset = size.width * (0.018 + CGFloat(i) * 0.007)
                    context.stroke(
                        Path(ellipseIn: CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)),
                        with: .color(.white.opacity(i.isMultiple(of: 9) ? 0.34 : 0.12)),
                        lineWidth: i.isMultiple(of: 9) ? 1 : 0.5
                    )
                }
            }
            Circle()
                .fill(LinearGradient(colors: [Theme.lilac, Theme.violet], startPoint: .top, endPoint: .bottom))
                .scaleEffect(0.362)
            Circle().stroke(.white.opacity(0.65), lineWidth: 2).scaleEffect(0.337)
            Circle().fill(Theme.ink).scaleEffect(0.048)
                .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 14).scaleEffect(0.048))
            GeometryReader { geo in
                Image(systemName: "waveform")
                    .font(.system(size: geo.size.width * 0.065, weight: .bold))
                    .foregroundStyle(.white)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.405)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Sampul tanpa berkas gambar tetap konsisten di grid, daftar, dan pemutar.
/// Gunakan ID album, bukan hashValue yang berubah setiap peluncuran.
struct CoverIllustration: View {
    let id: Int64

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.scaleBy(x: side / 200, y: side / 200)
            let bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
            let pale = Color(red: 0.94, green: 0.9, blue: 1)
            let ink = Theme.ink
            let purple = Theme.violet
            let lilac = Theme.lilac
            let variant = id.magnitude % 4
            let phase = CGFloat(id.magnitude % 11) * 3
            let sky = Gradient(colors: variant.isMultiple(of: 2)
                               ? [ink, purple, lilac, pale] : [pale, lilac, purple])
            context.fill(Path(bounds), with: .linearGradient(
                sky, startPoint: .zero, endPoint: CGPoint(x: 65, y: 185)
            ))

            switch variant {
            case 0, 1:
                // Lanskap berlapis.
                let x = variant == 0 ? 105 + phase : 39 + phase
                let sun = CGRect(x: x, y: 33, width: 58, height: 58)
                context.fill(Path(ellipseIn: sun), with: .color(variant == 0 ? pale : ink))
                for layer in 0..<6 {
                    var hills = Path()
                    hills.move(to: CGPoint(x: 0, y: 201))
                    let base = 96 + CGFloat(layer * 15)
                    for step in 0...50 {
                        let u = CGFloat(step * 4)
                        let angle = (u + phase + CGFloat(layer * 44)) / 39
                        let y = base + sin(angle) * 21 + sin(angle * 2.5) * 6 + cos(angle * 5.4) * 2
                        hills.addLine(to: CGPoint(x: u, y: y))
                    }
                    hills.addLine(to: CGPoint(x: 200, y: 201))
                    hills.closeSubpath()
                    context.fill(hills, with: .color(ink.opacity(0.22 + Double(layer) * 0.15)))
                }
            case 2:
                // Lengkungan cahaya dan anak tangga yang mengarah ke horizon.
                for i in 0..<9 {
                    let inset = CGFloat(i * 10)
                    let rect = CGRect(x: inset, y: -19 + inset, width: 200 - inset * 2, height: 248)
                    let arch = Path(roundedRect: rect, cornerRadius: rect.width / 2)
                    context.fill(arch, with: .color(i == 8 ? pale : ink.opacity(0.17)))
                    context.stroke(arch, with: .color(lilac.opacity(0.55)), lineWidth: 1)
                }
                for i in 0..<9 {
                    let width = 40 + CGFloat(i * i * 3)
                    let y = 128 + CGFloat(i * i)
                    let step = CGRect(x: 100 - width / 2, y: y, width: width, height: 100)
                    context.fill(Path(step), with: .color(ink))
                    context.fill(Path(CGRect(x: step.minX, y: y, width: width, height: 1.5)),
                                 with: .color(lilac))
                }
            default:
                // Cetakan garis bergelombang.
                for i in 0..<32 {
                    let offset = CGFloat(i * 9)
                    var line = Path()
                    line.move(to: CGPoint(x: -5, y: offset - 65))
                    line.addCurve(to: CGPoint(x: 205, y: offset - 8),
                                  control1: CGPoint(x: 96 + phase, y: offset + 165),
                                  control2: CGPoint(x: 90, y: offset - 210))
                    context.stroke(line, with: .color(ink), lineWidth: 4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
