import LeliBrambasCore
import AVFoundation
import AVKit
import os
import SwiftUI
import XCTest
@testable import Premiere

@MainActor
final class PlaybackTests: XCTestCase {
    func testBundledVideo() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        try await exercise(url)
    }

    /// Exercise AVKit's real presentation and restoration policy even on
    /// Simulators which do not offer a floating Picture in Picture window.
    func testNativePlayerRestorationAndAirPlay() async throws {
        func activeScene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
        }
        for _ in 0..<120 {
            if activeScene() != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let scene = try XCTUnwrap(activeScene())
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)
        let downloads = Downloads(directory: directory)
        let url = try XCTUnwrap(Bundle.main.url(forResource: "archive-16x9", withExtension: "mp4"))
        let film = PlayerScreen(item: FixtureCatalog.items[0], url: url, startAt: 0,
                                useCellular: false, save: { _, _, _ in })
        let host = UIHostingController(rootView: film.environment(downloads).overlay {
            AirPlayButton().frame(width: 44, height: 44)
        })
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKeyAndVisible()
        }
        for _ in 0..<120 {
            if host.presentedViewController is AVPlayerViewController { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        func routePicker(_ view: UIView) -> AVRoutePickerView? {
            if let picker = view as? AVRoutePickerView { return picker }
            for child in view.subviews {
                if let picker = routePicker(child) { return picker }
            }
            return nil
        }
        let picker = try XCTUnwrap(routePicker(host.view))
        XCTAssertTrue(picker.prioritizesVideoDevices)
        let screen = try XCTUnwrap(host.presentedViewController as? AVPlayerViewController)
        XCTAssertTrue(screen.allowsPictureInPicturePlayback)
        XCTAssertTrue(screen.player?.allowsExternalPlayback == true)
        let delegate = try XCTUnwrap(screen.delegate)
        XCTAssertEqual(delegate.playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart?(screen), false)
        let restored = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        delegate.playerViewController?(screen, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler: { result in
            restored.withLock { $0 = result }
        })
        XCTAssertEqual(restored.withLock { $0 }, true)
        delegate.playerViewController?(AVPlayerViewController(), restoreUserInterfaceForPictureInPictureStopWithCompletionHandler: { result in
            restored.withLock { $0 = result }
        })
        XCTAssertEqual(restored.withLock { $0 }, false)
        print("AVKit Picture in Picture support on test device", AVPictureInPictureController.isPictureInPictureSupported())
    }

    // Runs only in the explicitly selected live scheme. Keep media and transport
    // addresses in memory. Never attach a private screenshot or frame.
    func testLiveStream() async throws {
        guard ProcessInfo.processInfo.environment["PREMIERE_VERIFY_LIVE"] == "1"
        else { throw XCTSkip("Use the Live Check scheme for this network test.") }
        let items: [LeliBrambasCore.MediaItem]
        do { items = try await Catalogue.live() }
        catch { XCTFail("The live catalogue request or validation failed."); return }
        guard let url = items.compactMap(\.playURL).first else {
            return XCTFail("The live catalogue has no playable films.")
        }
        try await exercise(url)
    }

    private func exercise(_ url: URL) async throws {
        let player = AVPlayer()
        let item = AVPlayerItem(url: url)
        let video = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(video)
        player.isMuted = true
        player.replaceCurrentItem(with: item)
        defer { player.pause(); player.replaceCurrentItem(with: nil) }
        player.play()
        for _ in 0..<200 {
            if item.status == .failed { return XCTFail("AVPlayerItem failed to load") }
            let time = player.currentTime()
            if time.seconds > 0.6 && video.hasNewPixelBuffer(forItemTime: time) {
                player.pause()
                let position = CMTime(seconds: 3, preferredTimescale: 600)
                let sought = await player.seek(to: position, toleranceBefore: .zero, toleranceAfter: .zero)
                XCTAssertTrue(sought)
                XCTAssertEqual(player.currentTime().seconds, 3, accuracy: 0.35)
                player.play()
                for _ in 0..<80 {
                    if player.currentTime().seconds > 3.5 { return }
                    try await Task.sleep(for: .milliseconds(100))
                }
                XCTFail("Playback did not resume after seeking")
                return
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTFail("No video frame reached the output within 30 seconds.")
    }
}
