#!/usr/bin/env swift
// Run with 'swift Scripts/prepare-ribbon.swift <master.png>' from apps/apple-tv.
// The source is photographic. Keep the original RGB reflections at native resolution.
import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

let fs = FileManager.default
let root = URL(fileURLWithPath: fs.currentDirectoryPath)
guard CommandLine.arguments.count == 2,
      fs.fileExists(atPath: "Premiere/Config/Assets.xcassets"),
      fs.fileExists(atPath: "MobileApp/Assets.xcassets"),
      fs.fileExists(atPath: "TVApp/Base.lproj/Assets.xcassets") else {
    print("From apps/apple-tv run swift Scripts/prepare-ribbon.swift <master.png>")
    exit(1)
}
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined()
        == "16cff1f617e2dd980a2a9db259011cf8aba711bcd64601ccdc39cab2b792b54d",
      let input = CGImageSourceCreateWithData(data as CFData, nil),
      let master = CGImageSourceCreateImageAtIndex(input, 0, nil),
      master.width == 1254, master.height == 1254 else {
    print("Use the original 1254 px Gold Ribbon P Plus Cinema Icon PNG.")
    exit(1)
}

let side = master.width
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func bitmap(_ width: Int, _ height: Int, opaque: Bool = false) -> CGContext {
    let alpha = opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                     bytesPerRow: width * 4, space: rgb,
                     bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | alpha.rawValue)!
}

func place(_ image: CGImage, width: Int, height: Int, fitHeight: CGFloat,
           opaque: Bool = false) -> CGImage {
    let canvas = bitmap(width, height, opaque: opaque)
    if opaque {
        canvas.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    canvas.interpolationQuality = .high
    let fitWidth = fitHeight * CGFloat(image.width) / CGFloat(image.height)
    canvas.draw(image, in: CGRect(x: (CGFloat(width) - fitWidth) / 2,
                                  y: (CGFloat(height) - fitHeight) / 2,
                                  width: fitWidth, height: fitHeight))
    return canvas.makeImage()!
}

func update(_ file: URL, with bytes: Data) throws {
    if (try? Data(contentsOf: file)) != bytes {
        try bytes.write(to: file, options: .atomic)
    }
}

func save(_ image: CGImage, _ path: String) throws {
    let url = root.appendingPathComponent(path)
    try fs.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let output = NSMutableData()
    guard let writer = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
    try update(url, with: output as Data)
}

func metadata(_ images: [[String: Any]], in folder: String, icon: Bool = false) throws {
    var contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1] as [String: Any]]
    if !icon { contents["properties"] = ["template-rendering-intent": "original"] }
    let json = try JSONSerialization.data(withJSONObject: contents, options: [.sortedKeys, .prettyPrinted])
    try update(root.appendingPathComponent(folder + "/Contents.json"), with: json + Data([10]))
}

// The blue field has negligible red. In a narrow band around the silhouette recover
// fractional pixel coverage against nearby gold, unmatting the blue to avoid fringes.
let original = bitmap(side, side)
original.draw(master, in: CGRect(x: 0, y: 0, width: side, height: side))
let pixels = original.data!.assumingMemoryBound(to: UInt8.self)
let isolated = bitmap(side, side)
let ink = isolated.data!.assumingMemoryBound(to: UInt8.self)
for y in 210..<1044 {
    for x in 309..<945 {
        let i = (side * y + x) * 4
        let red = Int(pixels[i])
        if red <= 12 { continue }
        if red < 247 {
            var low = 255, high = 0, bg = i
            for dy in -2...2 {
                for dx in -2...2 {
                    let j = i + (dy * side + dx) * 4
                    if Int(pixels[j]) < low { low = Int(pixels[j]); bg = j }
                    high = max(high, Int(pixels[j]))
                }
            }
            if low <= 12 && high > 128 {
                let coverage = 255 * (red - low) / (high - low)
                for c in 0..<3 {
                    let value = Int(pixels[i + c]) - (255 - coverage) * Int(pixels[bg + c]) / 255
                    ink[i + c] = UInt8(max(0, min(coverage, value)))
                }
                ink[i + 3] = UInt8(coverage)
                continue
            }
        }
        // A deep shadow under the ribbon fold can fall below the normal
        // gold threshold. Where no blue is adjacent retain it unchanged.
        if red < 128 && pixels[i + 2] > pixels[i + 1] { continue }
        for c in 0..<4 { ink[i + c] = pixels[i + c] }
    }
}
let clearIcon = isolated.makeImage()!
let emblem = clearIcon.cropping(to: CGRect(x: 309, y: 210, width: 636, height: 834))!
let mobile = ["Premiere/Config/Assets.xcassets": "RibbonIcon", "MobileApp/Assets.xcassets": "AppIcon"]
let tv = "TVApp/Base.lproj/Assets.xcassets"

// Mobile dark appearance uses the system's background. Keep the tinted source
// grayscale and the store source fully opaque, with the original navy vignette.
let standard = place(master, width: 1024, height: 1024, fitHeight: 1024, opaque: true)
let dark = place(clearIcon, width: 1024, height: 1024, fitHeight: 1024)
let gray = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                     space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!,
                     bitmapInfo: CGImageAlphaInfo.none.rawValue)!
gray.draw(standard, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
let tinted = gray.makeImage()!

for (catalogue, name) in mobile {
    let folder = "\(catalogue)/\(name).appiconset"
    var entries: [[String: Any]] = []
    for (appearance, icon) in [("", standard), ("dark", dark), ("tinted", tinted)] {
        let file = name + (appearance.isEmpty ? "" : "-" + appearance) + ".png"
        try save(icon, folder + "/" + file)
        var entry: [String: Any] = ["filename": file, "idiom": "universal", "platform": "ios", "size": "1024x1024"]
        if !appearance.isEmpty {
            entry["appearances"] = [["appearance": "luminosity", "value": appearance]]
        }
        entries.append(entry)
    }
    try metadata(entries, in: folder, icon: true)
}

for catalogue in Array(mobile.keys) + [tv] {
    for name in ["RibbonEmblem", "RibbonLaunch"] {
        let folder = "\(catalogue)/\(name).imageset"
        var entries: [[String: Any]] = []
        let maximum = catalogue == tv ? 2 : 3
        for scale in 1...maximum {
            let file = name + (scale == 1 ? "" : "@\(scale)x") + ".png"
            let mark: CGImage
            if name == "RibbonLaunch" {
                mark = place(emblem, width: 96 * scale, height: 96 * scale, fitHeight: CGFloat(88 * scale))
            } else if scale == maximum {
                mark = emblem
            } else {
                let height = emblem.height * scale / maximum
                mark = place(emblem, width: emblem.width * scale / maximum, height: height, fitHeight: CGFloat(height))
            }
            try save(mark, folder + "/" + file)
            entries.append(["filename": file, "idiom": catalogue == tv ? "tv" : "universal", "scale": "\(scale)x"])
        }
        try metadata(entries, in: folder)
    }
}

// tvOS needs a fully opaque back plate under the two separate planes. Sample
// the master vignette outside the mark in annuli, so moving either layer
// cannot expose a baked-in duplicate of the mark.
let brands = tv + "/App Icon & Top Shelf Image.brandassets"
let shades = 24
var samples = [SIMD4<Double>](repeating: .zero, count: shades)
for y in stride(from: 0, to: side, by: 4) {
    for x in stride(from: 0, to: side, by: 4) {
        let i = (side * y + x) * 4
        guard pixels[i] < 12 else { continue }
        let d = hypot(Double(x - side / 2), Double(y - side / 2))
        let index = Int((d / Double(side / 2) * Double(shades - 1)).rounded())
        guard index < shades - 1 else { continue }
        samples[index] += SIMD4(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]), 1)
    }
}

var colors = [CGColor]()
for sample in samples.reversed() {
    if sample.w > 0 {
        let avg = sample / (255 * sample.w)
        colors.insert(CGColor(srgbRed: avg.x, green: avg.y, blue: avg.z, alpha: 1), at: 0)
    } else {
        colors.insert(colors.first ?? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), at: 0)
    }
}
let vignette = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!

func plate(width: Int, height: Int, spread: CGFloat) -> CGContext {
    let backing = bitmap(width, height, opaque: true)
    backing.saveGState()
    backing.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
    backing.scaleBy(x: spread, y: 1)
    backing.drawRadialGradient(vignette, startCenter: .zero, startRadius: 0,
                               endCenter: .zero, endRadius: CGFloat(height) * 0.62,
                               options: .drawsAfterEndLocation)
    backing.restoreGState()
    return backing
}

let ribbon = bitmap(side, side), plus = bitmap(side, side)
let bounds = CGRect(x: 0, y: 0, width: side, height: side)
let lowerRight = CGRect(x: 578, y: 0, width: 320, height: side - 775)
ribbon.draw(clearIcon, in: bounds)
ribbon.clear(lowerRight)
plus.clip(to: lowerRight)
plus.draw(clearIcon, in: bounds)
for (width, height, suffix) in [(400, 240, ""), (800, 480, "@2x"), (1280, 768, "")] {
    let store = width == 1280
    let stack = brands + (store ? "/App Icon - App Store.imagestack" : "/App Icon.imagestack")
    let background = plate(width: width, height: height, spread: 1.18)
    let iconHeight = CGFloat(height) * 1.08
    let middle = place(ribbon.makeImage()!, width: width, height: height, fitHeight: iconHeight)
    let front = place(plus.makeImage()!, width: width, height: height, fitHeight: iconHeight)
    for (name, image) in [("Foreground", front), ("Middle", middle), ("Background", background.makeImage()!)] {
        let folder = "\(stack)/\(name).imagestacklayer/Content.imageset"
        try save(image, "\(folder)/\(name)\(suffix).png")
    }
}

// Use the same Inter artwork as the app. Lay out in 720 pt space to keep
// the complete product name in the shared central region of both shelf sizes.
let fontURL = root.appendingPathComponent("Premiere/App/Fonts/inter.ttf")
let baseFont = CGFont(CGDataProvider(url: fontURL as CFURL)!)!
let inter = CTFontCreateWithGraphicsFont(baseFont, 125, nil, nil)
let weight = NSNumber(value: 0x77676874) // 'wght'
let descriptor = CTFontDescriptorCreateCopyWithVariation(CTFontCopyFontDescriptor(inter), weight, 600)
let face = CTFontCreateWithGraphicsFont(baseFont, 125, nil, descriptor)

func topShelf(width: Int, scale: Int) -> CGImage {
    let ctx = plate(width: width * scale, height: 720 * scale, spread: 2.45)
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    let label = NSAttributedString(string: "MyPremierePlus", attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): face,
        NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
    ])
    let line = CTLineCreateWithAttributedString(label)
    let text = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let markHeight: CGFloat = 240
    let markWidth = markHeight * CGFloat(emblem.width) / CGFloat(emblem.height)
    let gap: CGFloat = 62
    let start = (CGFloat(width) - text.width - gap - markWidth) / 2
    ctx.interpolationQuality = .high
    ctx.draw(emblem, in: CGRect(x: start, y: 360 - markHeight / 2, width: markWidth, height: markHeight))
    ctx.textPosition = CGPoint(x: start + markWidth + gap - text.minX, y: 360 - text.midY)
    ctx.setTextDrawingMode(.clip)
    CTLineDraw(line, ctx)
    let stops: [CGFloat] = [1, 0.96, 0.80, 1, 0.93, 0.72, 0.38, 1]
    let finish = CGGradient(colorSpace: rgb, colorComponents: stops, locations: nil, count: 2)!
    ctx.drawLinearGradient(finish, start: CGPoint(x: 0, y: 420), end: CGPoint(x: 0, y: 300),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return ctx.makeImage()!
}

for (width, suffix) in [(1920, ""), (2320, "Wide")] {
    let folder = brands + "/Top Shelf Image" + (suffix.isEmpty ? "" : " Wide") + ".imageset"
    var entries: [[String: Any]] = []
    for scale in [1, 2] {
        let file = "TopShelf" + suffix + (scale == 1 ? "" : "@2x") + ".png"
        try save(topShelf(width: width, scale: scale), folder + "/" + file)
        entries.append(["filename": file, "idiom": "tv", "scale": "\(scale)x"])
    }
    try metadata(entries, in: folder)
}
