#!/usr/bin/env swift
// Jalankan dari akar proyek dengan swift Scripts/make-icons.swift.
// Sumber flat digambar ulang per ukuran. Versi 3D memakai PNG 1024 dari ImageGen.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func drawSleeve(_ c: CGContext, size: CGFloat) {
    c.setFillColor(rgb(0xDED7FF))
    c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    c.translateBy(x: 502, y: 497)
    c.rotate(by: -12 * .pi / 180)
    c.translateBy(x: -512, y: -512)
    let center = CGPoint(x: 512, y: 432)
    func circle(_ r: CGFloat, _ color: Int) {
        c.setFillColor(rgb(color))
        c.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r*2, height: r*2))
    }
    circle(308, 0x1A1429)
    c.setFillColor(rgb(0x453B63))
    c.move(to: center)
    c.addArc(center: center, radius: 308, startAngle: -.pi * 0.74, endAngle: -.pi * 0.54, clockwise: false)
    c.fillPath()
    if size >= 48 {
        c.setStrokeColor(rgb(0x1A1429))
        c.setLineWidth(9)
        for radius: CGFloat in [168, 207, 246, 285] {
            c.addArc(center: center, radius: radius, startAngle: -.pi, endAngle: 0, clockwise: false)
            c.strokePath()
        }
    }
    circle(126, 0xFF9253)
    circle(26, 0x1A1429)
    c.setFillColor(rgb(0x6D28D9))
    c.move(to: CGPoint(x: 244, y: 420))
    c.addLine(to: CGPoint(x: 324, y: 420))
    c.addCurve(to: CGPoint(x: 700, y: 420), control1: CGPoint(x: 418, y: 577), control2: CGPoint(x: 606, y: 577))
    c.addArc(tangent1End: CGPoint(x: 852, y: 420), tangent2End: CGPoint(x: 852, y: 870), radius: 72)
    c.addArc(tangent1End: CGPoint(x: 852, y: 870), tangent2End: CGPoint(x: 172, y: 870), radius: 72)
    c.addArc(tangent1End: CGPoint(x: 172, y: 870), tangent2End: CGPoint(x: 172, y: 420), radius: 72)
    c.addArc(tangent1End: CGPoint(x: 172, y: 420), tangent2End: CGPoint(x: 244, y: 420), radius: 72)
    c.fillPath()
    c.setFillColor(rgb(0xFFFFFF))
    c.move(to: CGPoint(x: 443, y: 691))
    c.addArc(tangent1End: CGPoint(x: 443, y: 573), tangent2End: CGPoint(x: 639, y: 691), radius: 28)
    c.addArc(tangent1End: CGPoint(x: 639, y: 691), tangent2End: CGPoint(x: 443, y: 809), radius: 28)
    c.addArc(tangent1End: CGPoint(x: 443, y: 809), tangent2End: CGPoint(x: 443, y: 573), radius: 28)
    c.fillPath()
}

func drawWave(_ c: CGContext, size: CGFloat) {
    c.setFillColor(rgb(0x171330))
    c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    c.translateBy(x: 512, y: 512)
    c.setLineCap(.round)
    c.setLineWidth(106)
    c.setStrokeColor(rgb(0xB09AFF))
    for angle: CGFloat in [0, .pi] {
        let sweep = CGFloat.pi * 0.355
        c.addArc(center: .zero, radius: 312, startAngle: angle - sweep, endAngle: angle + sweep, clockwise: false)
        c.strokePath()
    }
    c.setLineWidth(90)
    c.setStrokeColor(rgb(0x62F8D6))
    for (i, y) in [64, 191, 98].enumerated() {
        let x = (i - 1) * 135
        c.move(to: CGPoint(x: x, y: -y))
        c.addLine(to: CGPoint(x: x, y: y))
        c.strokePath()
    }
}

// Latar ungu dan baki lavender mengikuti warna perpustakaan.
func drawNote(_ ctx: CGContext, size: CGFloat) {
    let violet = rgb(0x6D28D9)
    let lilac = rgb(0xD8C3FF)
    let white = CGColor(gray: 1, alpha: 1)
    ctx.setFillColor(violet)
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    // Baki unduhan.
    ctx.setLineWidth(92)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(lilac)
    ctx.move(to: CGPoint(x: 208, y: 596))
    ctx.addArc(tangent1End: CGPoint(x: 208, y: 806),
               tangent2End: CGPoint(x: 816, y: 806), radius: 142)
    ctx.addArc(tangent1End: CGPoint(x: 816, y: 806),
               tangent2End: CGPoint(x: 816, y: 596), radius: 142)
    ctx.addLine(to: CGPoint(x: 816, y: 596))
    ctx.strokePath()

    // Bendera dan tangkai menyatu dengan piringan.
    ctx.setFillColor(white)
    ctx.move(to: CGPoint(x: 504, y: 536))
    ctx.addLine(to: CGPoint(x: 504, y: 211))
    ctx.addCurve(to: CGPoint(x: 583, y: 170), control1: CGPoint(x: 504, y: 163), control2: CGPoint(x: 548, y: 148))
    ctx.addCurve(to: CGPoint(x: 786, y: 391), control1: CGPoint(x: 677, y: 232), control2: CGPoint(x: 805, y: 210))
    ctx.addCurve(to: CGPoint(x: 744, y: 409), control1: CGPoint(x: 784, y: 417), control2: CGPoint(x: 766, y: 426))
    ctx.addCurve(to: CGPoint(x: 604, y: 339), control1: CGPoint(x: 698, y: 371), control2: CGPoint(x: 664, y: 368))
    ctx.addLine(to: CGPoint(x: 604, y: 536))
    ctx.fillPath()
    ctx.fillEllipse(in: CGRect(x: 308, y: 388, width: 296, height: 296))
    ctx.setFillColor(violet)
    ctx.fillEllipse(in: CGRect(x: 394, y: 474, width: 124, height: 124))
    if size >= 48 {
        ctx.setFillColor(white)
        ctx.fillEllipse(in: CGRect(x: 437, y: 517, width: 38, height: 38))
    }
}

typealias Drawing = (CGContext, CGFloat) -> Void

func render(px: Int, mac: Bool, draw: Drawing) throws -> CGImage {
    let alpha: CGImageAlphaInfo = mac ? .premultipliedLast : .noneSkipLast
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }

    c.translateBy(x: 0, y: CGFloat(px))
    c.scaleBy(x: CGFloat(px) / 1024, y: -CGFloat(px) / 1024)
    // iOS memasang mask sendiri. Di Mac, sisakan tepi transparan untuk Dock.
    if mac {
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                          cornerWidth: 185, cornerHeight: 185, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -CGFloat(px) * 0.014),
                    blur: CGFloat(px) * 0.028, color: CGColor(gray: 0, alpha: 0.23))
        c.addPath(tile)
        c.fillPath()
        c.restoreGState()
        c.addPath(tile)
        c.clip()
        c.translateBy(x: 100, y: 100)
        c.scaleBy(x: 824/1024, y: 824/1024)
    }
    draw(c, CGFloat(px) * (mac ? 824/1024 : 1))
    guard let image = c.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let partial = url.appendingPathExtension("partial")
    guard let dest = CGImageDestinationCreateWithURL(
        partial as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    try publish(partial, to: url)
}

let files = FileManager.default
func publish(_ partial: URL, to url: URL) throws {
    if files.fileExists(atPath: url.path) {
        _ = try files.replaceItemAt(url, withItemAt: partial)
    } else {
        try files.moveItem(at: partial, to: url)
    }
}

func export(_ folder: URL, draw: Drawing) throws {
    let ios = folder.appendingPathComponent("ios")
    let temp = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
    try files.createDirectory(at: ios, withIntermediateDirectories: true)
    try files.createDirectory(at: temp, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: temp) }

    for points in [20, 29, 40, 60, 76, 83.5] {
        let label = points == 83.5 ? "83.5" : String(Int(points))
        for scale in 2...3 where points <= 60 || scale == 2 {
            let name = "AppIcon\(label)x\(label)@\(scale)x.png"
            let px = Int(points * Double(scale))
            try writePNG(render(px: px, mac: false, draw: draw), to: ios.appendingPathComponent(name))
        }
    }
    for points in [16, 32, 128, 256, 512] {
        for scale in 1...2 {
            let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
            try writePNG(render(px: points * scale, mac: true, draw: draw),
                         to: temp.appendingPathComponent(name))
        }
    }
    let output = folder.appendingPathComponent("OffMusic.icns")
    let partial = folder.appendingPathComponent("OffMusic.partial.icns")
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    tool.arguments = ["-c", "icns", temp.path, "-o", partial.path]
    try tool.run()
    tool.waitUntilExit()
    guard tool.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    try publish(partial, to: output)
}

let root = URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent("Assets/Icons")
let designs: [(String, Drawing)] = [("Sleeve", drawSleeve), ("Wave", drawWave), ("Note", drawNote)]
for (name, draw) in designs {
    let flat = root.appendingPathComponent(name + "-Flat")
    try export(flat, draw: draw)
    try writePNG(render(px: 1024, mac: false, draw: draw), to: flat.appendingPathComponent("icon-1024.png"))

    let sculpted = root.appendingPathComponent(name + "-3D")
    let url = sculpted.appendingPathComponent("icon-1024.png")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == 1024, image.height == 1024 else {
        print("Periksa sumber ikon 3D berukuran 1024 px di \(url.path)")
        exit(1)
    }
    try export(sculpted) { context, _ in
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: 1024)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    }
    print("Ikon \(name) untuk iOS dan macOS siap.")
}
