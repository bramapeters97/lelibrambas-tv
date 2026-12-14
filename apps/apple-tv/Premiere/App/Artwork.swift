import ImageIO
import LeliBrambasCore
import SwiftUI

enum Palette {
    static let ink = Color(red: 0.034, green: 0.035, blue: 0.045)
    static let gold = Color(red: 0.95, green: 0.81, blue: 0.54)
}

/// An ephemeral session keeps posters and catalogue titles out of disk caches.
/// Only the decoded thumbnails are cached and are evictable under memory pressure.
actor Stills {
    static let shared = Stills()
    private let session = URLSession(configuration: .ephemeral)
    private let cache = NSCache<NSString, Still>()
    private var generation = UUID()

    init() { cache.totalCostLimit = 48 * 1024 * 1024 }

    func clear() {
        generation = UUID()
        cache.removeAllObjects()
    }

    func load(_ source: String, pixels: Int) async -> Still? {
        let key = "\(pixels):\(source)" as NSString
        if let result = cache.object(forKey: key) { return result }
        guard let url = URL(string: source), url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        do {
            let requestGeneration = generation
            let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
            guard !Task.isCancelled, generation == requestGeneration, let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode), data.count < 24 * 1024 * 1024,
                  let still = Still(data, pixels: pixels) else { return nil }
            cache.setObject(still, forKey: key, cost: still.image.bytesPerRow * still.image.height)
            return still
        } catch { return nil }
    }
}

final class Still: Sendable {
    let image: CGImage
    let tint: Color

    init?(_ data: Data, pixels: Int) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        self.image = image
        // Downsample the artwork into a single sRGB swatch for the title's backdrop.
        var rgb = [UInt8](repeating: 0, count: 4)
        rgb.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                    bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.interpolationQuality = .high
            context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let floor = Double(rgb.prefix(3).min() ?? 0) * 0.64
        func channel(_ i: Int) -> Double { (Double(rgb[i]) - floor) / 255 }
        tint = Color(red: channel(0), green: channel(1), blue: channel(2))
    }

    #if DEBUG
    static let scenes = [1: "lake", 2: "coast", 3: "cinema", 4: "cinema", 5: "mountains", 6: "garden"]
    @MainActor private static var previews: [Int: Still] = [:]
    @MainActor static func preview(_ item: MediaItem) -> Still? {
        guard item.posterURL.hasPrefix("fixture://") else { return nil }
        if let existing = previews[item.id] { return existing }
        guard let name = scenes[item.id],
              let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let data = try? Data(contentsOf: url), let result = Still(data, pixels: 1280) else { return nil }
        previews[item.id] = result
        return result
    }
    #endif
}

/// Use the same normalized, bounded focal point for the crop editor and Home.
struct HeaderCrop: View {
    let image: UIImage
    let focal: UnitPoint

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let scale = max(w / max(image.size.width, 1), h / max(image.size.height, 1))
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: w, height: h)
                .offset(x: (0.5 - focal.x) * (image.size.width * scale - w),
                        y: (0.5 - focal.y) * (image.size.height * scale - h))
        }
        .clipped()
    }
}

struct Artwork: View {
    @Environment(FamilyStyle.self) private var style
    let item: MediaItem
    var cinematic = false
    var header: UIImage?
    var focal = UnitPoint.center
    var useBackdrop = false
    var arrival = false
    @Environment(Downloads.self) private var downloads
    @State private var downloaded: Still?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var still: Still? {
        #if DEBUG
        if let preview = Still.preview(item) { return preview }
        #endif
        return downloaded
    }

    var body: some View {
        let source = (cinematic || useBackdrop) ? item.backdropURL ?? item.posterURL : item.posterURL
        let scene = item.id < 0 && item.posterURL.hasPrefix("stock://")
            ? StudioScene(rawValue: String(item.posterURL.dropFirst(8))) : nil
        let stock = scene.flatMap { UIImage(named: $0.rawValue) }
        let header = header ?? stock ?? (still == nil ? downloads.artwork(for: item) : nil)
        let image = header == nil ? still : nil
        GeometryReader { proxy in
            // Let large titles grow down onto solid ink instead of enlarging
            // the backdrop until it sits behind every line of text.
            let height = cinematic ? min(proxy.size.height, 525) : proxy.size.height
            ZStack {
                style.theme.base
                if arrival, let artwork = header ?? image.map({ UIImage(cgImage: $0.image) }) {
                    PosterField(image: artwork, lake: source.hasPrefix("fixture://lantern"))
                } else if let header {
                    HeaderCrop(image: header, focal: focal).frame(width: proxy.size.width, height: height)
                } else if let image {
                    let width = proxy.size.width
                    let ratio = CGFloat(image.image.width) / CGFloat(image.image.height)
                    let photo = Image(decorative: image.image, scale: 1).resizable()
                    let bias = useBackdrop && source.hasPrefix("fixture://lantern") ? -0.44 : 0
                    photo.scaledToFill().frame(width: width, height: height)
                        .offset(x: CGFloat(bias) * max(0, height * ratio - width))
                } else {
                    style.theme.gradient
                    if !arrival { GoldMark(symbol: style.options.logo).frame(width: 36).opacity(0.55) }
                }
                if cinematic {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.76), location: 0),
                        .init(color: .black.opacity(0.28), location: 0.24),
                        .init(color: .clear, location: 0.36),
                        .init(color: (image?.tint ?? style.theme.base).opacity(opaque ? 1 : 0.88), location: 0.83),
                        .init(color: style.theme.base, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [.clear, style.theme.base.opacity(0.85), style.theme.base],
                                   startPoint: UnitPoint(x: 0.5, y: 0.40), endPoint: .bottom)
                }
            }
            .frame(width: proxy.size.width, height: height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: self.header == nil ? [source, item.posterURL] : []) {
            downloaded = nil
            if header != nil || source.hasPrefix("fixture://") { return }
            let pixels = (cinematic || useBackdrop) ? 1800 : 780
            var result = await Stills.shared.load(source, pixels: pixels)
            if result == nil, source != item.posterURL, !Task.isCancelled {
                result = await Stills.shared.load(item.posterURL, pixels: pixels)
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.22)) { downloaded = result }
        }
    }
}

/// One decoded image drives the sharp subject, feathered middle distance and
/// atmospheric surround. Blur stays behind the text and all hit targets.
private struct PosterField: View {
    let image: UIImage
    let lake: Bool
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let wide = w > h && !type.isAccessibilitySize
            let depth = wide ? h : h * 0.745
            let anchor = UnitPoint(x: lake ? (wide ? 0.1 : 0.035) : 0.5, y: 0.36)
            let centre = UnitPoint(x: wide ? 0.26 : 0.5, y: 0.345)
            let destination: UnitPoint = wide ? .trailing : .bottom
            let edge: UnitPoint = wide ? .leading : .top
            ZStack(alignment: .top) {
                Color(red: 0.009, green: 0.016, blue: 0.032)
                imageLayer(w, h, anchor: anchor)
                    .scaleEffect(1.36)
                    .blur(radius: min(64, w * 0.10), opaque: true)
                    .opacity(solid ? 0.16 : 0.45)

                let primary = imageLayer(w, depth, anchor: anchor)
                primary.scaleEffect(1.07)
                    .blur(radius: 12, opaque: true)
                    .mask(LinearGradient(stops: [
                        .init(color: .white, location: 0.26), .init(color: .white.opacity(0.84), location: 0.54),
                        .init(color: .white.opacity(0.31), location: 0.78), .init(color: .clear, location: 0.99)
                    ], startPoint: edge, endPoint: destination))
                primary
                    .mask {
                        RadialGradient(stops: [
                            .init(color: .white, location: 0.27), .init(color: .white.opacity(0.97), location: 0.46),
                            .init(color: .white.opacity(0.58), location: 0.73), .init(color: .clear, location: 1)
                        ], center: centre, startRadius: 0, endRadius: wide ? w * 0.58 : max(w * 0.79, depth * 0.68))
                        .mask(LinearGradient(stops: [
                            .init(color: .white, location: 0.37), .init(color: .white.opacity(0.86), location: 0.52),
                            .init(color: .white.opacity(0.49), location: 0.66), .init(color: .clear, location: 0.88)
                        ], startPoint: edge, endPoint: destination))
                    }
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.40), location: 0),
                    .init(color: .clear, location: 0.16),
                    .init(color: .black.opacity(wide ? 0.20 : 0.02), location: 0.34),
                    .init(color: .black.opacity(wide ? 0.55 : 0.41), location: 0.55),
                    .init(color: .black.opacity(0.56), location: 0.71),
                    .init(color: .black.opacity(0.79), location: 1)
                ], startPoint: edge, endPoint: destination)
                if wide {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.36), location: 0),
                        .init(color: .clear, location: 0.24),
                        .init(color: .black.opacity(0.16), location: 0.41),
                        .init(color: .black.opacity(0.50), location: 0.72),
                        .init(color: .black.opacity(0.68), location: 1)
                    ],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    private func imageLayer(_ width: CGFloat, _ height: CGFloat, anchor: UnitPoint) -> some View {
        HeaderCrop(image: image, focal: anchor)
            .frame(width: width, height: height)
            .scaleEffect(1.018)
    }
}
