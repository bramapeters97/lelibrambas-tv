import AVFoundation
import LeliBrambasCore
import SwiftUI

// ViewerProfile is the same source file as on Apple TV. Match its three colours.
enum LBColor {
    static let cyan = Color(red: 112 / 255, green: 216 / 255, blue: 1)
    static let indigo = Color(red: 130 / 255, green: 117 / 255, blue: 1)
    static let gold = Color(red: 233 / 255, green: 199 / 255, blue: 120 / 255)
}

struct Arrival: View {
    let familyName: String
    let showsIntro: Bool
    @Environment(FamilySession.self) private var session
    var preview: HomeOptions? = nil
    var previewTheme: FamilyTheme? = nil
    var previewTypeface: FamilyTypeface? = nil
    var onPreviewEnd: (() -> Void)? = nil
    let onSelect: (ViewerProfile) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = ArrivalTimeline.Phase.background
    @State private var jingle = ArrivalJingle()

    static var profiles: [ViewerProfile] {
        #if DEBUG
        if testing {
            let names = [("Alex & Sky", "AS"), ("Jo & Rowan", "JR"), ("Sam & Jules", "SJ")]
            return zip(ViewerProfile.all, names).map { profile, label in
                ViewerProfile(id: profile.id, name: label.0, initials: label.1, accentHex: profile.accentHex)
            }
        }
        #endif
        return ViewerProfile.all
    }

    private static var testing: Bool {
        #if DEBUG
        DebugLaunchOptions.fixtureMode || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    static var mutePlayback: Bool {
        #if DEBUG
        testing && !ProcessInfo.processInfo.arguments.contains("--preview-music")
        #else
        false
        #endif
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if showsIntro && phase != .completed {
                CinemaIdent(familyName: familyName, phase: phase, options: preview ?? session.style.options,
                            theme: previewTheme ?? session.style.theme, typeface: previewTypeface ?? session.style.typeface)
                    .overlay(alignment: .bottomTrailing) {
                        if phase != .background {
                            Button("Skip", action: finish)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.82))
                                .frame(minWidth: 60, minHeight: 44)
                                .padding(.trailing, 12)
                                .accessibilityLabel("Skip intro")
                                .accessibilityIdentifier("intro-skip")
                        }
                    }
                    .task { await run() }
                    .onChange(of: scenePhase) { _, value in
                        if value == .background { finish() }
                        if value == .inactive { Task { await jingle.stop() } }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
                        Task { await jingle.stop() }
                    }
                    .onDisappear { Task { await jingle.stop() } }
                    .transition(.opacity)
            } else {
                ViewerChooser(onSelect: onSelect)
                    .transition(reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.982)))
            }
        }
        .task(id: scenePhase) {
            if preview == nil && scenePhase == .active { await session.prepareCover() }
        }
        .shieldWhenInactive(scenePhase != .active)
    }

    private func run() async {
        do {
            for step in ArrivalTimeline.steps(reduced: reduced) {
                try await Task.sleep(for: step.delay)
                guard phase != .completed else { return }
                if step.phase == .lights && scenePhase == .active {
                    await jingle.play((preview ?? session.style.options).score, muted: Self.mutePlayback, reduced: reduced)
                }
                try Task.checkCancellation()
                guard phase != .completed else { return }
                if step.phase == .completed {
                    finish()
                } else {
                    phase = step.phase
                }
            }
        } catch {
            await jingle.stop()
        }
    }

    private func finish() {
        guard phase != .completed else { return }
        if let onPreviewEnd {
            Task { await jingle.stop(); onPreviewEnd() }
            return
        }
        Task { await jingle.stop() }
        withAnimation(.easeOut(duration: reduced ? 0.18 : 0.30)) { phase = .completed }
    }
}

// These are intervals, not absolute timestamps. They reproduce IntroPresentation on tvOS.
enum ArrivalTimeline {
    enum Phase: Int { case background, lights, mark, copy, hold, completed }

    static func steps(reduced: Bool) -> [(phase: Phase, delay: Duration)] {
        [
            (.lights, .seconds(1)),
            (.mark, .milliseconds(reduced ? 120 : 1_150)),
            (.copy, .milliseconds(reduced ? 120 : 600)),
            (.hold, .milliseconds(reduced ? 180 : 1_200)),
            (.completed, .seconds(3))
        ]
    }
}

// Audio setup and teardown are serialized away from the render thread. A stopped
// intro cannot start playing after the user has left, even if preparation races Skip.
actor ArrivalJingle {
    private let owner = UUID()
    private var stopped = false

    func play(_ score: CinemaScore, muted: Bool, reduced: Bool) async {
        guard !stopped, !Task.isCancelled, let url = score.playbackURL else { return }
        _ = await FilmAudio.shared.startMusic(url, owner: owner, muted: muted, shortIntro: reduced)
        if stopped || Task.isCancelled { await FilmAudio.shared.stopMusic(owner) }
    }

    func stop() async {
        stopped = true
        await FilmAudio.shared.stopMusic(owner)
    }
}

struct CinemaIdent: View {
    let familyName: String
    let phase: ArrivalTimeline.Phase
    let options: HomeOptions
    var theme: FamilyTheme = .midnight
    var typeface: FamilyTypeface = .inter
    @Environment(\.accessibilityReduceMotion) private var reduced

    // Normalized coordinates and onset delays from the Apple TV light field.
    private static let lights: [(x: CGFloat, y: CGFloat, delay: Double)] = [
        (0.24, 0.22, 0.05), (0.38, 0.18, 0.15), (0.56, 0.19, 0.25), (0.70, 0.26, 0.12),
        (0.26, 0.39, 0.30), (0.72, 0.41, 0.38), (0.27, 0.58, 0.20), (0.72, 0.60, 0.45),
        (0.24, 0.78, 0.38), (0.40, 0.79, 0.50), (0.58, 0.78, 0.58), (0.74, 0.72, 0.28),
        (0.49, 0.28, 0.65), (0.49, 0.43, 0.42), (0.49, 0.57, 0.52), (0.49, 0.71, 0.62),
        (0.33, 0.49, 0.75), (0.64, 0.49, 0.70)
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let scale = min(1.02, size.width / 538, size.height / 590)
            let mark = phase.rawValue >= ArrivalTimeline.Phase.mark.rawValue
            let copy = phase.rawValue >= ArrivalTimeline.Phase.copy.rawValue
            ZStack {
                RadialGradient(
                    colors: [Color(red: 11 / 255, green: 20 / 255, blue: 39 / 255), .black],
                    center: .center, startRadius: 0, endRadius: max(size.width, size.height) * 0.4356
                )
                RadialGradient(
                    colors: [theme.glow.opacity(0.3), .clear],
                    center: UnitPoint(x: 0.5, y: 0.47), startRadius: 0, endRadius: min(size.width, size.height) * 0.32
                )
                lightField(visible: phase != .background)
                    .frame(width: 420, height: 320)
                    .scaleEffect(scale * (options.logo == .ribbon ? 1.10 : 1))
                    .offset(y: -50 * scale)
                GoldMark(symbol: options.logo, selected: mark)
                    .frame(width: 163 * scale, height: 163 * scale)
                    .shadow(color: LBColor.gold.opacity(0.22), radius: 30 * scale)
                    .opacity(mark ? 1 : 0)
                    .scaleEffect(mark || reduced ? 1 : 0.92)
                    .animation(animation(1), value: mark)
                    .offset(y: -48 * scale)
                VStack(spacing: 12 * scale) {
                    Text(familyName)
                        .font(typeface.font(size: 44 * scale, relativeTo: .title).weight(.semibold))
                        .tracking(0.85 * scale)
                        .accessibilityIdentifier("intro-title")
                    if options.showTagline {
                        Text(options.tagline.uppercased())
                        .font(.system(size: max(10, 16 * scale)))
                        .foregroundStyle(LBColor.gold)
                        .accessibilityLabel(options.tagline)
                        .accessibilityIdentifier("intro-subtitle")
                    }
                }
                .tracking(2.8 * scale)
                .lineLimit(1).minimumScaleFactor(0.45)
                .frame(width: max(1, size.width - 36))
                .opacity(copy ? 1 : 0)
                .offset(y: (copy || reduced ? 150 : 162) * scale)
                .animation(animation(0.8), value: copy)
                if phase == .hold {
                    ProgressView().tint(LBColor.gold)
                        .offset(y: 236 * scale)
                        .accessibilityLabel("Loading")
                        .accessibilityIdentifier("intro-loader")
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro-screen")
        .accessibilityValue(options.score.title)
    }

    private func lightField(visible: Bool) -> some View {
        ZStack {
            ForEach(Self.lights.indices, id: \.self) { index in
                let light = Self.lights[index]
                let insideMark = options.logo == .ribbon && index >= 12 && phase.rawValue >= ArrivalTimeline.Phase.mark.rawValue
                Circle()
                    .fill(LBColor.gold)
                    .frame(width: 5, height: 5)
                    .shadow(color: LBColor.gold.opacity(0.58), radius: 16)
                    .opacity(visible && !insideMark ? 0.78 : 0)
                    .animation(animation(0.33), value: insideMark)
                    .scaleEffect(visible || reduced ? 1 : 0.1)
                    .offset(x: visible || reduced ? 0 : -90, y: visible || reduced ? 0 : 50)
                    .position(x: light.x * 420, y: light.y * 320)
                    .animation(animation(2.2, delay: light.delay), value: visible)
            }
        }
        .accessibilityHidden(true)
    }

    private func animation(_ seconds: Double, delay: Double = 0) -> Animation {
        reduced ? .easeOut(duration: 0.18) : .timingCurve(0.25, 0.1, 0.25, 1, duration: seconds).delay(delay)
    }
}
