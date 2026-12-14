import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
#if canImport(UIKit)
import UIKit
#endif
@testable import Premiere

@MainActor
final class FamilyStyleTests: XCTestCase {
    private let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    func testDefaultsNamesAndPalettesPersist() throws {
        let style = FamilyStyle(directory: directory)
        XCTAssertEqual(style.displayName, "MyPremierePlus")
        XCTAssertEqual(style.theme, .midnight)
        XCTAssertEqual(style.typeface, .inter)
        XCTAssertNil(style.headerImage)
        XCTAssertNil(style.storageError)
        XCTAssertEqual(FamilyTheme.allCases.count, 5)
        for theme in FamilyTheme.allCases {
            try style.apply(name: "  Blue    Lantern+  ", theme: theme, typeface: .jakarta, header: nil)
            let restored = FamilyStyle(directory: directory)
            XCTAssertEqual(restored.displayName, "Blue Lantern+")
            XCTAssertEqual(restored.theme, theme)
            XCTAssertEqual(restored.typeface, .jakarta)
        }
        try style.apply(name: "  ", theme: .amber, typeface: .sora, header: nil)
        XCTAssertEqual(style.displayName, "MyPremierePlus")
        try style.apply(name: String(repeating: "é", count: 51), theme: .plum, typeface: .sora, header: nil)
        XCTAssertEqual(style.familyName.count, 50)
        style.reset()
        let reset = FamilyStyle(directory: directory)
        XCTAssertEqual(reset.displayName, "MyPremierePlus")
        XCTAssertEqual(reset.theme, .midnight)
        XCTAssertEqual(reset.typeface, .inter)
    }

    func testHeaderIsResizedStrippedSavedAndRemoved() async throws {
        let original = try syntheticPhoto()
        let jpeg = try await FamilyStyle.prepareHeader(original)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let info = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(info[kCGImagePropertyPixelWidth] as? Int, 2048)
        XCTAssertNil(info[kCGImagePropertyGPSDictionary])
        XCTAssertNil(info[kCGImagePropertyIPTCDictionary])
        XCTAssertNil(info[kCGImagePropertyTIFFDictionary])
        XCTAssertNil(jpeg.range(of: Data("Synthetic Artist".utf8)))
        let style = FamilyStyle(directory: directory)
        try style.apply(name: "North Sea", theme: .ocean, typeface: .outfit, header: jpeg)
        let restored = FamilyStyle(directory: directory)
        XCTAssertEqual(restored.headerData, jpeg)
        XCTAssertNotNil(restored.headerImage)
        XCTAssertEqual(restored.displayName, "North Sea")
        try restored.apply(name: "North Sea", theme: .ocean, typeface: .outfit, header: nil)
        XCTAssertNil(FamilyStyle(directory: directory).headerData)
    }

    func testMalformedPhotoDoesNotReplacePreviousAppearance() async throws {
        let style = FamilyStyle(directory: directory)
        try style.apply(name: "Festival", theme: .amber, typeface: .manrope, header: nil)
        do {
            _ = try await FamilyStyle.prepareHeader(Data("invalid".utf8))
            XCTFail("Accepted invalid image data")
        } catch { XCTAssertFalse(error.localizedDescription.isEmpty) }
        XCTAssertThrowsError(try style.apply(name: "Rejected", theme: .forest, typeface: .inter, header: Data()))
        XCTAssertEqual(style.displayName, "Festival")
        XCTAssertEqual(FamilyStyle(directory: directory).theme, .amber)
    }

    func testStorageFailureDoesNotPublishDraft() throws {
        try Data().write(to: directory)
        let style = FamilyStyle(directory: directory)
        XCTAssertThrowsError(try style.apply(name: "Draft", theme: .ocean, typeface: .outfit, header: nil))
        XCTAssertEqual(style.displayName, "MyPremierePlus")
    }

    #if canImport(UIKit)
    func testAllBundledFontsLoadAndScaleWithDynamicType() throws {
        XCTAssertEqual(FamilyTypeface.allCases.count, 10)
        let normal = UITraitCollection(preferredContentSizeCategory: .large)
        let larger = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)
        let metrics = UIFontMetrics(forTextStyle: .body)
        for face in FamilyTypeface.allCases {
            let font = try XCTUnwrap(UIFont(name: face.postScriptName, size: 17), face.name)
            XCTAssertEqual(font.fontName, face.postScriptName)
            XCTAssertGreaterThan(metrics.scaledFont(for: font, compatibleWith: larger).pointSize,
                                 metrics.scaledFont(for: font, compatibleWith: normal).pointSize)
        }
    }
    #endif

    private func syntheticPhoto() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 3072, height: 1536, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.4, blue: 0.7, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 3072, height: 1536))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil))
        let metadata: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "Synthetic Artist"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 0.125, kCGImagePropertyGPSLatitudeRef: "N"]
        ]
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
