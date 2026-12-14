import Foundation
import ImageIO
import LeliBrambasCore
import Observation
import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
typealias FamilyHeaderImage = UIImage
#else
import AppKit
typealias FamilyHeaderImage = NSImage
#endif

enum FamilyTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case midnight, ocean, plum, forest, amber
    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    // MyPremiereCore's native welcome palettes and corresponding accents.
    private var colours: (glow: UInt32, base: UInt32, accent: UInt32) {
        switch self {
        case .midnight: (0x233C62, 0x101F37, 0xEDC778)
        case .ocean:    (0x164967, 0x071822, 0x83C9EF)
        case .plum:     (0x432C55, 0x100C1C, 0xD5A9E9)
        case .forest:   (0x2A4938, 0x0A1610, 0xB5CF9B)
        case .amber:    (0x594329, 0x181008, 0xF0C687)
        }
    }

    private func colour(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double(rgb >> 16) / 255,
              green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var glow: Color { colour(colours.glow) }
    var base: Color { colour(colours.base) }
    var accent: Color { colour(colours.accent) }
    var gradient: LinearGradient {
        LinearGradient(colors: [glow, base, colour(0x060B14)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum FamilyTypeface: String, CaseIterable, Identifiable, Codable, Sendable {
    case inter, manrope, dmSans = "dm-sans", jakarta, outfit, sora, lora, playfair, cormorant, baskerville
    var id: String { rawValue }
    var name: String {
        switch self {
        case .dmSans: "DM Sans"
        case .jakarta: "Plus Jakarta Sans"
        case .playfair: "Playfair Display"
        case .cormorant: "Cormorant Garamond"
        case .baskerville: "Libre Baskerville"
        default: rawValue.capitalized
        }
    }

    // The bundled variable fonts include named instances. The first face in
    // a file may be Thin or Light, so select Regular explicitly.
    var postScriptName: String {
        switch self {
        case .dmSans: "DMSans-9ptRegular"
        case .outfit: "Outfit-Thin_Regular"
        default: name.replacingOccurrences(of: " ", with: "") + "-Regular"
        }
    }

    func font(size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(postScriptName, size: size, relativeTo: style)
    }

    func font(_ style: Font.TextStyle) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        default: size = 17
        }
        let scaled = font(size: size, relativeTo: style)
        return style == .headline ? scaled.weight(.semibold) : scaled
    }
}

struct HomeOptions: Codable, Equatable {
    enum Feature: String, Codable, CaseIterable {
        case latest = "Latest upload", library = "Choose from library", daily = "Daily pick"
    }
    enum Edge: String, Codable, CaseIterable {
        case left = "Left", centre = "Centre", right = "Right"

        var alignment: Alignment {
            switch self { case .left: .leading; case .centre: .center; case .right: .trailing }
        }
        var text: TextAlignment {
            switch self { case .left: .leading; case .centre: .center; case .right: .trailing }
        }
    }
    struct Placement: Codable, Equatable {
        var edge = Edge.centre
        var lower = false
    }

    var logo = GoldSymbol.ribbon
    // An absent key in a previous archive means the original launch jingle.
    var scoreID: String? = CinemaScore.goldenHour.id
    var score: CinemaScore {
        get { scoreID.flatMap(CinemaScore.init(rawValue:)) ?? .original }
        set { scoreID = newValue.id }
    }
    var tagline = "Our stories. Our cinema."
    var showTagline = true
    var accent: FamilyTheme?
    var intro = true
    var compact = false
    var feature = Feature.latest
    var filmID: Int?
    var photo = false
    var x = 0.5
    var y = 0.5
    var mark = Placement(edge: .left)
    var subtitle = Placement(edge: .left)
    var order: [String] = []
    var hidden: Set<String> = []

    static let baseShelves = ["Continue Watching", "Recently Added", "Collections", "My Favourites",
                              "Featured", "For You", "On TV"]

    func shelves(_ sections: [CatalogSection]) -> [String] {
        let current = Self.baseShelves + sections.map { "category:" + $0.title }
        var available = Set(current)
        return (order + current).filter { available.remove($0) != nil }
    }

    @MainActor
    func featured(in archive: Archive, category: String? = nil, date: Date = Date()) -> MediaItem? {
        let matches = { (item: MediaItem) in category == nil || item.category == category }
        let candidates = archive.recent.filter(matches)
        switch feature {
        case .library:
            if let pick = candidates.first(where: { $0.id == filmID }), archive.playbackURL(for: pick) != nil { return pick }
        case .daily:
            let playable = candidates.filter { archive.playbackURL(for: $0) != nil }
            guard !playable.isEmpty else { break }
            let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
            return playable.sorted { $0.id < $1.id }[day % playable.count]
        default: break
        }
        return candidates.first { archive.playbackURL(for: $0) != nil } ?? candidates.first ?? archive.items.first(where: matches)
    }
}

@MainActor
@Observable
final class FamilyStyle {
    nonisolated static let defaultName = CinemaBrand.name
    private struct Appearance: Codable {
        var name = FamilyStyle.defaultName
        var theme = FamilyTheme.midnight
        var typeface = FamilyTypeface.inter
        var header: Data?
        var options: HomeOptions?
        var brandVersion: Int? = 2
    }

    private let file: URL
    private var saved = Appearance()
    private(set) var headerImage: FamilyHeaderImage?
    var storageError: String?
    var familyName: String { saved.name }
    var displayName: String { saved.name }
    var theme: FamilyTheme { saved.theme }
    var typeface: FamilyTypeface { saved.typeface }
    var options: HomeOptions { saved.options ?? HomeOptions(photo: saved.header != nil) }
    var accent: Color { (options.accent ?? saved.theme).accent }
    var headerData: Data? { saved.header }

    init(directory: URL? = nil) {
        let root = directory ?? URL.applicationSupportDirectory
        file = root.appending(path: "Premiere/Appearance-v1.plist")
        do {
            let data = try Data(contentsOf: file)
            var appearance = try PropertyListDecoder().decode(Appearance.self, from: data)
            // Only the old unversioned factory value is migrated. A subsequent
            // deliberate family name (even the same spelling) survives relaunch.
            if appearance.brandVersion == nil, appearance.name == "LELIBRAMBAS+" {
                appearance.name = Self.defaultName
                if appearance.options?.logo == .clapperboard { appearance.options?.logo = .ribbon }
            }
            if appearance.options == nil {
                var defaults = HomeOptions(photo: appearance.header != nil)
                defaults.score = .original
                appearance.options = defaults
            }
            headerImage = try appearance.header.map(Self.decodeHeader)
            saved = appearance
        } catch CocoaError.fileReadNoSuchFile {
            // Detect upgrades before FamilySession creates the first roster.
            // Keep the first-launch decision independent of appearance drafts.
            let folder = file.deletingLastPathComponent()
            let marker = FamilyFile<[String]>(root, "InitialScore.plist")
            let previous = ["Profiles-v1.plist", "Library-v1.json"].contains {
                FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
            } || FileManager.default.fileExists(atPath: root.appending(path: "Profiles").path)
            let initial = (try? marker.read())?.first.flatMap(CinemaScore.init(rawValue:))
            var defaults = HomeOptions()
            defaults.score = initial ?? (previous ? .original : .goldenHour)
            saved.options = defaults
            if !previous, initial == nil { try? marker.write([defaults.score.id]) }
        } catch {
            storageError = "Your saved appearance couldn’t be read. You can choose a new one in Settings."
        }
    }

    /// Keep the name, theme and processed photo together. One atomic write
    /// either publishes the complete draft or preserves the previous look.
    func apply(name: String, theme: FamilyTheme, typeface: FamilyTypeface, header: Data?, options: HomeOptions? = nil) throws {
        let trimmed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let title = trimmed.isEmpty ? Self.defaultName : String(trimmed.prefix(50))
        let next = Appearance(name: title, theme: theme, typeface: typeface, header: header, options: options ?? self.options)
        let image = header == saved.header ? headerImage : try header.map(Self.decodeHeader)
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        } catch {
            throw StyleError.storage
        }
        saved = next
        headerImage = image
        storageError = nil
    }

    func reset() {
        do {
            try apply(name: Self.defaultName, theme: .midnight, typeface: .inter, header: nil, options: HomeOptions())
        } catch { storageError = error.localizedDescription }
    }

    @concurrent
    static func prepareHeader(_ source: Data) async throws -> Data {
        try Task.checkCancellation()
        guard source.count <= 64 * 1024 * 1024 else { throw StyleError.tooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        guard let input = CGImageSourceCreateWithData(source as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary) else {
            throw StyleError.photo
        }
        try Task.checkCancellation()
        // Encode pixels only. Never copy the input container, location, camera
        // details, captions, embedded thumbnail or other source metadata.
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw StyleError.photo }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw StyleError.photo }
        try Task.checkCancellation()
        return result as Data
    }

    private static func decodeHeader(_ data: Data) throws -> FamilyHeaderImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width <= 2048,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height <= 2048,
              info[kCGImagePropertyGPSDictionary] == nil, info[kCGImagePropertyIPTCDictionary] == nil,
              info[kCGImagePropertyTIFFDictionary] == nil,
              let image = FamilyHeaderImage(data: data) else { throw StyleError.photo }
        return image
    }

    private enum StyleError: LocalizedError {
        case tooLarge, photo, storage
        var errorDescription: String? {
            switch self {
            case .tooLarge: "Choose a photo smaller than 64 MB."
            case .photo: "This photo couldn’t be prepared. Choose another image."
            case .storage: "Your changes couldn’t be saved. Check your device storage and try again."
            }
        }
    }
}
