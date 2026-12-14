import UIKit
import AVFoundation
import LeliBrambasCore
import XCTest
@testable import Premiere

@MainActor
final class SoundtrackTests: XCTestCase {
    let directory = FamilySession.fixtureRoot.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    func testUpgradeKeepsPreviousFamilyAndOriginalAudio() throws {
        let path = FamilyFile<[LocalProfile]>(directory, "Profiles-v1.plist")
        let seed = LocalProfile(Arrival.profiles[0], admin: true)
        try path.write([seed])
        let first = FamilySession(directory: directory)
        XCTAssertEqual(first.profiles, [seed])
        XCTAssertEqual(first.style.options.score, .original)
        XCTAssertEqual(first.style.options.logo, .ribbon)
        XCTAssertEqual(first.style.familyName, "MyPremierePlus")
        // Simulate the unversioned app, with no soundtrack field in its options.
        struct OldAppearance: Codable {
            var name = "LELIBRAMBAS+"
            var typeface = "manrope"
            var theme = "plum"
            var options = HomeOptions(logo: .clapperboard, scoreID: nil, intro: false)
        }
        let legacy = FamilyFile<OldAppearance>(directory, "Appearance-v1.plist")
        try legacy.write(OldAppearance())
        let oldBytes = try Data(contentsOf: legacy.path)
        let upgrade = FamilyStyle(directory: directory)
        XCTAssertEqual(upgrade.familyName, CinemaBrand.name)
        XCTAssertEqual(upgrade.options.logo, .ribbon)
        XCTAssertEqual(upgrade.options.score, .original)
        XCTAssertFalse(upgrade.options.intro)
        XCTAssertEqual(upgrade.typeface, .manrope)
        XCTAssertEqual(upgrade.theme, .plum)
        XCTAssertEqual(try Data(contentsOf: legacy.path), oldBytes)
        var named = OldAppearance(name: "Premiere at the Lighthouse")
        named.options.logo = .palm
        try legacy.write(named)
        let custom = FamilyStyle(directory: directory)
        XCTAssertEqual(custom.familyName, named.name)
        XCTAssertEqual(custom.options.logo, .palm)
        XCTAssertEqual(custom.options.score, .original)
        try custom.apply(name: "LELIBRAMBAS+", theme: .ocean, typeface: .jakarta, header: nil)
        XCTAssertEqual(FamilyStyle(directory: directory).displayName, "LELIBRAMBAS+")
        XCTAssertEqual(FamilyStyle(directory: directory).options.score, .original)
    }

    func testFreshLaunchDraftSilentAndReset() throws {
        let style = FamilySession(directory: directory).style
        XCTAssertEqual(style.options.score, .goldenHour)
        XCTAssertEqual(FamilySession(directory: directory).style.options.score, .goldenHour)
        var draft = style.options
        draft.score = .silent
        draft.tagline = "Made together"
        XCTAssertEqual(style.options.score, .goldenHour)
        try style.apply(name: "Lights", theme: .forest, typeface: .outfit, header: nil, options: draft)
        let restored = FamilySession(directory: directory)
        XCTAssertTrue(restored.showsIntro)
        XCTAssertEqual(restored.style.options.score, .silent)
        XCTAssertEqual(restored.style.options.tagline, "Made together")
        restored.style.reset()
        let reset = FamilyStyle(directory: directory)
        XCTAssertEqual(reset.displayName, CinemaBrand.name)
        XCTAssertEqual(reset.options.score, .goldenHour)
        XCTAssertEqual(reset.options.logo, .ribbon)
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, CinemaBrand.name)
        XCTAssertNotNil(UIImage(named: "RibbonEmblem"))
        XCTAssertNotNil(UIImage(named: "RibbonLaunch"))
    }

    func testEveryLocalRecordingPlaysAndItsWaveformIsIndexed() async throws {
        XCTAssertEqual(Set(CinemaScore.allCases.map(\.id)).count, 12)
        XCTAssertNil(CinemaScore.silent.playbackURL)
        let sound = FilmAudio.shared
        for score in CinemaScore.allCases where score != .silent {
            let url = try XCTUnwrap(score.playbackURL, score.title)
            let file = try AVAudioPlayer(contentsOf: url)
            XCTAssertEqual(file.numberOfChannels, 2)
            XCTAssertEqual(file.format.sampleRate, 48_000)
            XCTAssertEqual(file.duration, score.seconds, accuracy: 0.06)
            XCTAssertLessThan(file.duration, 5.95)
            XCTAssertEqual(score.waveform.count, 52)
            XCTAssertGreaterThan(Set(score.waveform).count, 12)
            let id = UUID()
            let success = await sound.startMusic(url, owner: id, muted: true)
            XCTAssertTrue(success, score.title)
            var moving = false
            for _ in 0..<40 {
                try await Task.sleep(for: .milliseconds(50))
                if let time = await sound.position(id), time > 0 { moving = true; break }
            }
            await sound.stopMusic(id)
            XCTAssertTrue(moving, score.title)
        }
    }

    func testVideoPreemptsMusicAndLateTeardownIsSafe() async throws {
        let url = try XCTUnwrap(CinemaScore.goldenHour.playbackURL)
        let old = UUID(), new = UUID(), video = UUID()
        let sound = FilmAudio.shared
        let first = await sound.startMusic(url, owner: old, muted: true)
        XCTAssertTrue(first)
        let switched = await sound.startMusic(url, owner: new, muted: true, shortIntro: true)
        XCTAssertTrue(switched)
        await sound.stopMusic(old)
        let obsolete = await sound.position(old)
        let playing = await sound.position(new)
        XCTAssertNil(obsolete)
        XCTAssertNotNil(playing)
        try await sound.activate(for: video)
        let removed = await sound.position(new)
        let denied = await sound.startMusic(url, owner: new, muted: true)
        await sound.release(video)
        XCTAssertNil(removed)
        XCTAssertFalse(denied)
        let missing = await sound.startMusic(directory.appending(path: "missing.m4a"), owner: old, muted: true)
        XCTAssertFalse(missing)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let corrupt = directory.appending(path: "corrupt.m4a")
        try Data("invalid".utf8).write(to: corrupt)
        let failed = await sound.startMusic(corrupt, owner: new, muted: true)
        XCTAssertFalse(failed)
    }

    func testInterruptedAuditionAndSkippedLaunchStayStopped() async throws {
        let audition = ScoreAudition()
        XCTAssertNil(audition.playing)
        for score in CinemaScore.allCases { audition.toggle(score) }
        XCTAssertNil(audition.playing)
        audition.toggle(.afterglow)
        try await Task.sleep(for: .milliseconds(330))
        XCTAssertEqual(audition.playing, .afterglow)
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertNil(audition.playing)
        let launch = ArrivalJingle()
        await launch.stop()
        await launch.play(.goldenHour, muted: true, reduced: false)
        try await Task.sleep(for: .milliseconds(110))
        XCTAssertNil(audition.playing)
        XCTAssertEqual(audition.progress, 0)
    }
}
