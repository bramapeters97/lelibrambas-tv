import AVFoundation
import XCTest
@testable import Premiere

final class ArrivalTests: XCTestCase {
    func testAppleTVTiming() {
        for reduced in [false, true] {
            let steps = ArrivalTimeline.steps(reduced: reduced)
            XCTAssertEqual(steps.map(\.phase), [.lights, .mark, .copy, .hold, .completed])
            let expected = reduced ? [1000, 1120, 1240, 1420, 4420] : [1000, 2150, 2750, 3950, 6950]
            var time = Duration.zero
            for (step, milliseconds) in zip(steps, expected) {
                time += step.delay
                XCTAssertEqual(time, .milliseconds(milliseconds))
            }
        }
    }

    @MainActor
    func testChooserUsesTVIdentitiesAndColours() {
        XCTAssertEqual(Arrival.profiles.map(\.id), ViewerProfile.all.map(\.id))
        XCTAssertEqual(Arrival.profiles.map(\.accentHex), ViewerProfile.all.map(\.accentHex))
    }

    @MainActor
    func testBundledTVJinglePlays() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "lelibrambas-plus-magical-app-launch-universal-192k",
                                               withExtension: "mp3"))
        let sound = try AVAudioPlayer(contentsOf: url)
        sound.volume = 0
        XCTAssertEqual(sound.duration, 4.824, accuracy: 0.06)
        XCTAssertTrue(sound.prepareToPlay())
        XCTAssertTrue(sound.play())
        defer { sound.stop() }
        // Audio startup on a cold Simulator can lag behind play() under load.
        for _ in 0..<40 {
            if sound.currentTime > 0 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertGreaterThan(sound.currentTime, 0)
    }
}
