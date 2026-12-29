#!/usr/bin/env swift
//
// Merender ikon aplikasi dari kode, bukan dari berkas gambar yang diedit
// manual di aplikasi desain.
//
// Alasannya sama dengan kenapa bundel .app dirakit lewat skrip: proyek ini
// tidak punya .xcodeproj, jadi tidak ada asset catalog yang mengurus ukuran
// turunan. Menggambarnya di sini berarti setiap ukuran dirender ulang pada
// resolusi aslinya — bukan hasil perkecilan satu PNG besar yang membuat garis
// tipis jadi buram di 29pt — dan perubahan desain cukup satu baris angka,
// bukan mengekspor belasan berkas satu per satu.
//
// Jalankan: swift Scripts/make-icon.swift
//
// Hasilnya masuk ke Assets/AppIcon/ dan ikut di-commit, supaya membangun
// aplikasi tidak mengharuskan menjalankan skrip ini lebih dulu.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Palet
//
// Diambil dari `Theme.Colors.accent`: nilai gelap (#A575F8) dan terang
// (#6D28D9) yang sama persis dipakai di dalam aplikasi, ditambah satu nada
// paling pekat sebagai ujung gradien. Ikonnya jadi satu keluarga warna dengan
// tampilan aplikasinya, bukan ungu acak yang kebetulan mirip.

let colorTop = CGColor(srgbRed: 0.647, green: 0.459, blue: 0.973, alpha: 1)
let colorMid = CGColor(srgbRed: 0.427, green: 0.157, blue: 0.851, alpha: 1)
let colorBottom = CGColor(srgbRed: 0.290, green: 0.086, blue: 0.639, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

// MARK: - Menggambar
//
// Seluruh koordinat ditulis dalam kanvas 1024×1024, lalu diskalakan ke ukuran
// yang diminta. Sumbu Y dibalik supaya angkanya dibaca dari atas seperti di
// kebanyakan alat desain, bukan dari bawah seperti bawaan CoreGraphics.

func makeContext(_ px: Int) -> CGContext {
    guard let ctx = CGContext(
        data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("gagal membuat konteks gambar \(px)px")
    }
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: 1, y: -1)
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    return ctx
}

/// Latar gradien ungu.
///
/// `rounded` dipakai untuk macOS, yang ikonnya menggambar sudut membulatnya
/// sendiri di dalam kanvas berpadding. iOS sebaliknya: gambarnya penuh sampai
/// tepi, dan sistem yang memasang topeng superelipsnya.
func drawBackground(_ ctx: CGContext, rounded: Bool) {
    ctx.saveGState()
    if rounded {
        ctx.addPath(CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
            cornerWidth: 185, cornerHeight: 185, transform: nil
        ))
        ctx.clip()
    } else {
        ctx.clip(to: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    }

    guard let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [colorTop, colorMid, colorBottom] as CFArray,
        locations: [0, 0.58, 1]
    ) else { fatalError("gagal membuat gradien") }

    // `drawsBefore/AfterEndLocation` wajib: tanpa itu, area di luar garis
    // gradien diagonal tidak ikut terisi dan sudut ikonnya jadi transparan.
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 200, y: 60), end: CGPoint(x: 830, y: 980),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()
}

/// Wadah terbuka di bawah not — bentuk baki unduhan yang sudah dikenal luas,
/// dipakai di sini sebagai "musik yang sudah turun ke perangkat".
func drawTray(_ ctx: CGContext) {
    let left: CGFloat = 236, right: CGFloat = 788
    let top: CGFloat = 548, bottom: CGFloat = 776

    let path = CGMutablePath()
    path.move(to: CGPoint(x: left, y: top))
    path.addArc(tangent1End: CGPoint(x: left, y: bottom),
                tangent2End: CGPoint(x: right, y: bottom), radius: 80)
    path.addArc(tangent1End: CGPoint(x: right, y: bottom),
                tangent2End: CGPoint(x: right, y: top), radius: 80)
    path.addLine(to: CGPoint(x: right, y: top))

    ctx.addPath(path)
    ctx.setStrokeColor(white)
    ctx.setLineWidth(70)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

/// Not seperdelapan: kepala miring, tangkai lurus, bendera melengkung.
///
/// Kepala sengaja dimiringkan −20° seperti not di partitur sungguhan; tangkai
/// tetap tegak lurus, bukan ikut miring, karena itu yang membuatnya terbaca
/// sebagai not musik alih-alih bentuk abstrak.
func drawNote(_ ctx: CGContext) {
    ctx.saveGState()
    // Diperkecil dan digeser turun sedikit supaya kepala notnya masuk ke dalam
    // mulut baki, bukan melayang di atasnya.
    ctx.translateBy(x: 512, y: 466)
    ctx.scaleBy(x: 0.82, y: 0.82)
    ctx.translateBy(x: -512, y: -460)

    let head = CGMutablePath()
    head.addEllipse(
        in: CGRect(x: -120, y: -95, width: 240, height: 190),
        transform: CGAffineTransform(translationX: 430, y: 546).rotated(by: -20 * .pi / 180)
    )

    let stem = CGPath(
        roundedRect: CGRect(x: 498, y: 186, width: 54, height: 392),
        cornerWidth: 12, cornerHeight: 12, transform: nil
    )

    let flag = CGMutablePath()
    flag.move(to: CGPoint(x: 546, y: 190))
    flag.addCurve(to: CGPoint(x: 724, y: 404),
                  control1: CGPoint(x: 668, y: 208), control2: CGPoint(x: 738, y: 296))
    flag.addCurve(to: CGPoint(x: 548, y: 348),
                  control1: CGPoint(x: 710, y: 300), control2: CGPoint(x: 642, y: 296))
    flag.closeSubpath()

    ctx.setFillColor(white)
    for path in [head, stem, flag] {
        ctx.addPath(path)
        ctx.fillPath()
    }
    ctx.restoreGState()
}

func renderIcon(px: Int, rounded: Bool) -> CGImage {
    let ctx = makeContext(px)
    drawBackground(ctx, rounded: rounded)
    drawTray(ctx)
    drawNote(ctx)
    guard let image = ctx.makeImage() else { fatalError("gagal merender \(px)px") }
    return image
}

// MARK: - Menulis berkas

let fileManager = FileManager.default
let root = URL(fileURLWithPath: fileManager.currentDirectoryPath)
let assets = root.appendingPathComponent("Assets/AppIcon", isDirectory: true)
let iosDir = assets.appendingPathComponent("ios", isDirectory: true)
let iconset = assets.appendingPathComponent("OffMusic.iconset", isDirectory: true)

func write(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else { fatalError("gagal menulis \(url.lastPathComponent)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("gagal menutup \(url.lastPathComponent)") }
}

try? fileManager.removeItem(at: iconset)
for dir in [assets, iosDir, iconset] {
    try! fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
}

// Pratinjau 1024 penuh, dipakai README dan nanti App Store.
write(renderIcon(px: 1024, rounded: false), to: assets.appendingPathComponent("icon-1024.png"))

// iOS — tanpa asset catalog, sistem mencari berkas lewat nama di
// `CFBundleIconFiles`, dengan akhiran @2x/@3x yang ditambahkannya sendiri.
let iosSizes: [(String, Int)] = [
    ("AppIcon20x20@2x", 40), ("AppIcon20x20@3x", 60),
    ("AppIcon29x29@2x", 58), ("AppIcon29x29@3x", 87),
    ("AppIcon40x40@2x", 80), ("AppIcon40x40@3x", 120),
    ("AppIcon60x60@2x", 120), ("AppIcon60x60@3x", 180),
    ("AppIcon76x76@2x", 152), ("AppIcon83.5x83.5@2x", 167),
    ("AppIcon1024x1024", 1024),
]
for (name, px) in iosSizes {
    write(renderIcon(px: px, rounded: false), to: iosDir.appendingPathComponent("\(name).png"))
}

// macOS — .icns dirakit dari .iconset lewat iconutil bawaan sistem.
let macSizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in macSizes {
    write(renderIcon(px: px, rounded: true), to: iconset.appendingPathComponent("\(name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path,
                      "-o", assets.appendingPathComponent("OffMusic.icns").path]
try! iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil gagal") }

// .iconset hanya bahan antara untuk iconutil — tidak perlu ikut di-commit.
try? fileManager.removeItem(at: iconset)

print("Ikon dibuat di Assets/AppIcon/ — \(iosSizes.count) berkas iOS, OffMusic.icns, dan icon-1024.png")
