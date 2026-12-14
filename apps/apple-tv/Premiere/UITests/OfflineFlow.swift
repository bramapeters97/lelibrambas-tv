import AVFoundation
import Network
import XCTest

/// A one-process, loopback-only origin in the test runner. The app must
/// really fetch the bytes. The film differs from its bundled debug clip.
private final class FilmOrigin {
    let listener: NWListener
    let delivery = XCTestExpectation(description: "The test origin sent an MP4 over HTTP")

    init(movie: Data) throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        // XCTest's synchronous element queries may hold the main queue.
        let queue = DispatchQueue(label: "PremiereTests.FilmOrigin")
        listener.newConnectionHandler = { [delivery] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                guard let data, String(decoding: data, as: UTF8.self).hasPrefix("GET /archive-16x9.mp4 ") else {
                    connection.cancel()
                    return
                }
                // AVPlayer probes byte ranges. Serve them from the same
                // controlled origin without counting them as file transfers.
                let request = String(decoding: data, as: UTF8.self).lowercased()
                var response = "200 OK"
                var range = 0..<movie.count
                var extra = ""
                if let marker = request.range(of: "range: bytes=") {
                    let values = request[marker.upperBound...].prefix { $0.isNumber || $0 == "-" }
                        .split(separator: "-", omittingEmptySubsequences: false)
                    guard values.count == 2, let start = Int(values[0]), start >= 0, start < movie.count else {
                        connection.cancel()
                        return
                    }
                    let end = min(movie.count - 1, Int(values[1]) ?? movie.count - 1)
                    guard end >= start else { connection.cancel(); return }
                    range = start..<(end + 1)
                    extra = "Content-Range: bytes \(start)-\(end)/\(movie.count)\r\n"
                    response = "206 Partial Content"
                }
                let header = "HTTP/1.1 \(response)\r\nContent-Type: video/mp4\r\nAccept-Ranges: bytes\r\n\(extra)Content-Length: \(range.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                let entireFile = extra.isEmpty
                connection.send(content: Data(header.utf8) + movie[range], completion: .contentProcessed { error in
                    if error == nil && entireFile { delivery.fulfill() }
                    connection.cancel()
                })
            }
        }
        listener.start(queue: queue)
    }

    /// The animated sun gives both the scrubber and screenshots a real,
    /// verifiable change across a seek. No production footage is used.
    static func sample() async throws -> Data {
        let name = UUID().uuidString + ".mp4"
        #if targetEnvironment(simulator)
        let url = URL(filePath: "/private/tmp").appending(path: name)
        #else
        let url = URL.temporaryDirectory.appending(path: name)
        #endif
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360
        ])
        if #available(iOS 26, *) {
            let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            for i in 0..<72 {
                try await receiver.append(CVReadOnlyPixelBuffer(unsafeBuffer: picture(i * 3)),
                                          with: CMTime(value: Int64(i), timescale: 2))
            }
            receiver.finish()
        } else {
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                                                               sourcePixelBufferAttributes: nil)
            writer.add(input)
            guard writer.startWriting() else { throw CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
            for i in 0..<72 {
                for _ in 0..<500 where !input.isReadyForMoreMediaData {
                    try await Task.sleep(for: .milliseconds(5))
                }
                guard input.isReadyForMoreMediaData,
                      adaptor.append(try picture(i * 3), withPresentationTime: CMTime(value: Int64(i), timescale: 2))
                else { throw CocoaError(.fileWriteUnknown) }
            }
            input.markAsFinished()
        }
        writer.endSession(atSourceTime: CMTime(seconds: 36, preferredTimescale: 6))
        await writer.finishWriting()
        guard writer.status == .completed else { throw CocoaError(.fileWriteUnknown) }
        return try Data(contentsOf: url)
    }

    private static func picture(_ frame: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let colour = CGColorSpaceCreateDeviceRGB()
        let status = CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard status == kCVReturnSuccess, let buffer else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: 640, height: 360,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                      space: colour, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue |
                                        CGImageAlphaInfo.premultipliedFirst.rawValue),
              let sky = CGGradient(colorSpace: colour, colorComponents: [
                0.06, 0.10, 0.25, 1, 0.69, 0.32, 0.40, 1, 1, 0.75, 0.45, 1, 0.04, 0.09, 0.17, 1
              ], locations: [0, 0.33, 0.63, 1], count: 4) else { throw CocoaError(.fileWriteUnknown) }
        context.translateBy(x: 0, y: 360)
        context.scaleBy(x: 1, y: -1)
        context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 360), options: [])
        let x = 170 + Double(frame) * 1.4
        context.setFillColor(red: 1, green: 0.92, blue: 0.66, alpha: 1)
        context.fillEllipse(in: CGRect(x: x - 36, y: 80 + Double(frame) * 0.38, width: 72, height: 72))
        for layer in 0...2 {
            context.setFillColor(red: 0.07, green: 0.10, blue: 0.21, alpha: 0.39 + 0.17 * Double(layer))
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: 230))
            for value in stride(from: 0, through: 640, by: 4) {
                let t = Double(value) * 0.018 + Double(layer * 2)
                let y = 172 + Double(layer) * 20 + 15 * sin(t) + 7 * cos(2.5 * t)
                context.addLine(to: CGPoint(x: Double(value), y: y))
            }
            context.addLine(to: CGPoint(x: 640, y: 230))
            context.fillPath()
        }
        context.setFillColor(red: 1, green: 0.84, blue: 0.52, alpha: 0.6)
        for row in 0..<32 {
            let xOffset = cos(Double(row * 29) + Double(frame) * 0.18)
            let width = 15 + Double(row) * xOffset
            context.fill(CGRect(x: x + 24 * xOffset, y: Double(232 + row * 3), width: width, height: 1))
        }
        return buffer
    }
}

@MainActor
final class OfflineFlow: XCTestCase {
    private let app = XCUIApplication()

    private func find(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    private func wait(_ id: String, timeout: TimeInterval = 10) -> XCUIElement {
        let view = find(id)
        XCTAssertTrue(view.waitForExistence(timeout: timeout), "Missing \(id)")
        return view
    }

    private func tap(_ id: String) {
        let view = wait(id)
        if !view.isHittable { app.swipeUp() }
        view.tap()
    }

    private func launch(_ flags: String...) {
        app.launchArguments = ["--ui-testing", "--test-arrival", "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"] + flags
        app.launch()
        if find("intro-skip").isHittable { find("intro-skip").tap() }
        let profile = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Alex & Sky")).firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        profile.tap()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }

    private func closePlayer() {
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close' OR label == 'Done'")).firstMatch
        if !close.isHittable {
            find("player-screen").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        }
        if close.isHittable { close.tap() } else { find("player-screen").swipeDown() }
        XCTAssertTrue(find("player-screen").waitForNonExistence(timeout: 5))
    }

    func testDownloadFromNativePlayer() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let origin = try await FilmOrigin(movie: FilmOrigin.sample())
        defer { origin.listener.cancel() }
        for _ in 0..<100 where origin.listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(50)) }
        let port = try XCTUnwrap(origin.listener.port)
        XCTAssertGreaterThan(port.rawValue, 0)
        app.launchArguments = ["--ui-testing", "--reset-fixtures", "--download-port", "\(port.rawValue)",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        wait("film-info-1")
        capture("78-StreamingSource")
        tap("film-info-1")
        wait("download-1")
        capture("79-StreamingDetails")
        tap("detail-play")
        let screen = wait("player-screen")
        XCTAssertNotEqual(screen.value as? String, "Local copy")
        let button = wait("player-download")
        if !button.isHittable { screen.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap() }
        XCTAssertTrue(button.isHittable)
        capture("76-PlayerDownload")
        button.tap()
        XCTAssertTrue(screen.exists)
        let response = await XCTWaiter.fulfillment(of: [origin.delivery], timeout: 12)
        XCTAssertEqual(response, .completed)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(screen.exists)
        closePlayer()
        wait("download-ready-1", timeout: 30)
        tap("download-ready-1")
        wait("download-play-1", timeout: 30)
        capture("77-PlayerTransferComplete")
    }

    func testRealDownloadAndColdPlayback() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let origin = try await FilmOrigin(movie: FilmOrigin.sample())
        defer { origin.listener.cancel() }
        for _ in 0..<100 where origin.listener.port?.rawValue ?? 0 == 0 { try await Task.sleep(for: .milliseconds(50)) }
        let port = try XCTUnwrap(origin.listener.port)
        XCTAssertGreaterThan(port.rawValue, 0)
        launch("--reset-fixtures", "--download-port", "\(port.rawValue)")
        tap("film-info-1")
        tap("download-1")
        let response = await XCTWaiter.fulfillment(of: [origin.delivery], timeout: 12)
        XCTAssertEqual(response, .completed)
        wait("download-ready-1", timeout: 30)
        tap("download-ready-1")
        wait("download-play-1")
        capture("70-Downloads")
        origin.listener.cancel()
        app.terminate()

        // No source, no catalogue and no substitution by the debug clip.
        launch("--offline")
        tap("home-downloads")
        tap("download-play-1")
        let screen = wait("player-screen")
        XCTAssertEqual(screen.value as? String, "Local copy")
        try await Task.sleep(for: .seconds(1))
        capture("71-OfflinePlayback")
        let seek = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'forward'")).firstMatch
        if !seek.isHittable {
            screen.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        }
        if seek.isHittable {
            seek.tap()
        } else {
            let slider = app.sliders.firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 2))
            slider.adjust(toNormalizedSliderPosition: 0.35)
        }
        try await Task.sleep(for: .seconds(1))
        capture("72-OfflineSeek")
        closePlayer()
        app.navigationBars.buttons.firstMatch.tap()
        tap("film-info-1")
        let resume = wait("detail-play")
        XCTAssertTrue(resume.label.contains("Resume"), "The seek must create a resume point.")
        capture("73-OfflineResume")
        resume.tap()
        XCTAssertEqual(wait("player-screen").value as? String, "Local copy")
        try await Task.sleep(for: .milliseconds(500))
        capture("74-OfflinePlayingAgain")
        closePlayer()
        tap("download-ready-1")
        tap("download-remove-1")
        tap("download-confirm-remove")
        wait("downloads-empty")
        capture("75-DownloadsEmpty")
    }
}
