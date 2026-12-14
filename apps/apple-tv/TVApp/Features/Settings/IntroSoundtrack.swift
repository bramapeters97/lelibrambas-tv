import AVFoundation
import LeliBrambasCore
import SwiftUI

struct TVIntroOptions: Codable, Equatable {
    var enabled = true
    var score: CinemaScore = .goldenHour
    private static let key = "tv.intro.preferences.v1"

    @MainActor
    static func load(
        from defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? ""
    ) -> Self {
        if let stored = defaults.data(forKey: key) {
            // Leave unknown future versions untouched until an explicit save.
            return (try? JSONDecoder().decode(Self.self, from: stored)) ?? Self(score: .original)
        }
        let previous = PlaybackProgressStore.hasProgress(in: defaults, domain: domain)
        let first = Self(score: previous ? .original : .goldenHour)
        // Remember the first-run decision before playback adds history.
        first.save(to: defaults)
        return first
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// The picker keeps only one player. A new request cancels any in-flight
/// transition, including the completion timer of the old clip.
@MainActor
final class TVScorePreview: ObservableObject {
    @Published private(set) var playing: CinemaScore?
    @Published private(set) var unavailable: CinemaScore?
    private let audio = BundledIntroAudioPlayer()
    private var operation: Task<Void, Never>?
    private var requested: CinemaScore?
    private var started = Date()
    private var duration: TimeInterval = 0

    var progress: Double {
        guard playing != nil, duration > 0 else { return 0 }
        return max(0, min(1, Date().timeIntervalSince(started) / duration))
    }

    func toggle(_ score: CinemaScore) {
        operation?.cancel()
        unavailable = nil
        requested = score == requested || score == .silent ? nil : score
        operation = Task { [weak self, requested, audio] in
            guard !Task.isCancelled else { return }
            await audio.stopBeforeSwitching()
            guard !Task.isCancelled else { return }
            self?.playing = nil
            guard let requested else { return }
            let length = await audio.play(score: requested, volume: IntroPresentation.jingleVolume)
            guard !Task.isCancelled else { return }
            guard let length else {
                self?.requested = nil
                self?.unavailable = requested
                return
            }
            self?.started = Date()
            self?.duration = length
            self?.playing = requested
            try? await Task.sleep(for: .seconds(length + 0.05))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        operation?.cancel()
        operation = nil
        requested = nil
        playing = nil
        audio.stop()
    }
}

struct TVSoundtrackPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Binding var selected: CinemaScore
    @StateObject private var preview = TVScorePreview()
    @FocusState private var focused: CinemaScore?

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 34) {
                LBLogo(size: 110)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Intro soundtrack")
                        .font(LBTypography.display(size: 56))
                        .accessibilityAddTraits(.isHeader)
                    Text("Choose the sound of your cinema.")
                        .font(LBTypography.body(size: 27))
                        .foregroundStyle(LBColor.textSecondary)
                }
                Spacer()
                LBSecondaryButton(action: close) { Text("Cancel") }
                    .accessibilityIdentifier("score-cancel")
            }
            .padding(.horizontal, 10)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 15) {
                    ForEach(CinemaScore.allCases) { score in
                        row(score)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 16)
            }
        }
        .frame(maxWidth: 1490)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(
                colors: [LBColor.surfaceRaised, Color(red: 0.017, green: 0.035, blue: 0.063), .black],
                center: .topLeading, startRadius: 0, endRadius: 2200
            )
            .ignoresSafeArea()
        }
        .foregroundStyle(LBColor.text)
        .defaultFocus($focused, selected)
        .onAppear { focused = selected }
        .onExitCommand(perform: close)
        .onDisappear { preview.stop() }
        .onChange(of: phase) { _, value in
            if value != .active { preview.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            preview.stop()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("score-picker")
    }

    private func close() {
        preview.stop()
        dismiss()
    }

    private func row(_ score: CinemaScore) -> some View {
        let chosen = score == selected
        let playing = preview.playing == score
        return HStack(spacing: 20) {
            Button {
                selected = score
                close()
            } label: {
                HStack(spacing: 26) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 31, weight: .medium))
                        .foregroundStyle(chosen ? LBColor.gold : LBColor.textMuted)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(score.title)
                            .font(LBTypography.title(size: 28))
                            .foregroundStyle(chosen ? LBColor.navigationGold : LBColor.text)
                        Text(score.mood)
                            .font(LBTypography.body(size: 21))
                            .foregroundStyle(LBColor.textSecondary)
                    }
                    Spacer()
                    Text(score.instruments)
                        .font(LBTypography.body(size: 20))
                        .foregroundStyle(LBColor.textSecondary)
                    if score != .silent {
                        TVWaveform(score: score, preview: preview)
                            .frame(width: 170, height: 45)
                        Text(score.seconds > 0 ? String(format: "%.2f s", score.seconds) : "–")
                            .font(LBTypography.caption(size: 20, weight: .medium).monospacedDigit())
                            .frame(width: 80, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 30)
                .frame(height: 113)
                .background(chosen ? LBColor.gold.opacity(0.13) : Color.white.opacity(0.055))
            }
            .buttonStyle(TVScoreButtonStyle(chosen: chosen))
            .focusEffectDisabled()
            .focused($focused, equals: score)
            .accessibilityLabel([score.title, score.mood, score.instruments, score.seconds > 0 ? String(format: "%.2f seconds", score.seconds) : ""].joined(separator: ", "))
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("score-select-\(score.id)")
            .onPlayPauseCommand { preview.toggle(score) }
            if score != .silent {
                Button {
                    preview.toggle(score)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: playing ? "stop.fill" : "play.fill")
                        Text(playing ? "Stop" : preview.unavailable == score ? "Retry" : "Play")
                    }
                    .font(LBTypography.title(size: 23))
                    .foregroundStyle(playing ? .black : LBColor.text)
                    .frame(width: 166, height: 86)
                    .background(playing ? LBColor.gold : Color.white.opacity(0.09))
                }
                .buttonStyle(TVScoreButtonStyle(chosen: playing))
                .focusEffectDisabled()
                .accessibilityLabel("\(playing ? "Stop" : "Play") \(score.title)")
                .accessibilityIdentifier("score-preview-\(score.id)")
                .onPlayPauseCommand { preview.toggle(score) }
            }
        }
        .focusSection()
    }
}

struct TVScoreButtonStyle: ButtonStyle {
    let chosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        LBCardButtonStyle(
            cornerRadius: 20, focusedScale: 1.01,
            unfocusedBorderColor: chosen ? LBColor.gold.opacity(0.82) : .white.opacity(0.12),
            focusedShadowColor: LBColor.gold.opacity(0.2), unfocusedShadowColor: .clear,
            focusedShadowRadius: 14, unfocusedShadowRadius: 0, shadowY: 3
        ).makeBody(configuration: configuration)
    }
}

private struct TVWaveform: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let score: CinemaScore
    @ObservedObject var preview: TVScorePreview

    var body: some View {
        let playing = preview.playing == score
        let samples = score.waveform
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !playing || reduceMotion)) { _ in
            let progress = playing ? (reduceMotion ? 1 : preview.progress) : 0
            Canvas { context, size in
                guard !samples.isEmpty else { return }
                let stride = size.width / CGFloat(samples.count)
                for (index, level) in samples.enumerated() {
                    let height = max(3, size.height * level)
                    let bar = CGRect(x: CGFloat(index) * stride, y: (size.height - height) / 2,
                                     width: stride * 0.65, height: height)
                    let played = CGFloat(index) / CGFloat(samples.count) < progress
                    context.fill(Path(roundedRect: bar, cornerRadius: 1.5),
                                 with: .color(played ? LBColor.gold : LBColor.textMuted.opacity(0.8)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
