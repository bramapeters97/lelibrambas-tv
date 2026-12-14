import AVFoundation
import Combine
import LeliBrambasCore
import SwiftUI

extension CinemaScore {
    var playbackURL: URL? {
        if self == .original {
            return Bundle.main.url(forResource: "lelibrambas-plus-magical-app-launch-universal-192k", withExtension: "mp3")
        }
        return url
    }
}

private struct ScoreWave: View {
    let score: CinemaScore
    var progress: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Canvas { context, size in
            let values = score.waveform
            let count = min(max(1, Int(size.width / 3.6)), values.count)
            guard count > 0 else { return }
            let dx = size.width / CGFloat(count)
            for i in 0..<count {
                let fraction = Double(i) / Double(count)
                let level = values[i * values.count / count]
                let distance = abs((progress ?? -1) - fraction)
                let pulse = reduced ? 0 : max(0, 1 - distance * 10)
                let height = max(2, size.height * (0.78 + 0.22 * pulse) * level)
                let bar = CGRect(x: CGFloat(i) * dx, y: (size.height - height) / 2, width: dx * 0.60, height: height)
                let tint = fraction <= (progress ?? -1) ? Palette.gold : .white.opacity(progress == nil ? 0.38 : 0.62)
                context.fill(Path(roundedRect: bar, cornerRadius: dx / 3), with: .color(tint))
            }
        }
        .frame(height: 25).accessibilityHidden(true)
    }
}

struct SoundtrackControl: View {
    let score: CinemaScore
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Intro soundtrack").font(.headline)
            Text("Choose the sound of your cinema.").font(.subheadline).foregroundStyle(.secondary)
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: score == .silent ? "speaker.slash" : "music.note")
                        .foregroundStyle(Palette.gold)
                    Text(score.title).font(.body.weight(.medium))
                    Spacer(minLength: 0)
                    ScoreWave(score: score).frame(maxWidth: 75)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                }
                .padding(16).background(.white.opacity(0.075), in: .rect(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Intro soundtrack").accessibilityValue(score.title)
            .accessibilityIdentifier("appearance-soundtrack")
            .padding(.top, 6)
        }
    }
}

@MainActor @Observable
final class ScoreAudition {
    private(set) var playing: CinemaScore?
    private(set) var progress: Double = 0
    var problem: String?
    private var task: Task<Void, Never>?
    private var owner: UUID?
    private var interruption: AnyCancellable?

    init() {
        interruption = NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] _ in Task { @MainActor in self?.stop() } }
    }

    func toggle(_ score: CinemaScore) {
        let repeated = playing == score
        stop()
        guard !repeated, score != .silent else { return }
        let id = UUID()
        owner = id
        playing = score
        task = Task {
            let muted = Arrival.mutePlayback
            guard let url = score.playbackURL,
                  await FilmAudio.shared.startMusic(url, owner: id, muted: muted) else {
                if owner == id {
                    problem = "Can’t play this preview. Close any playing video or try another soundtrack."
                    stop()
                }
                return
            }
            while !Task.isCancelled, owner == id, let position = await FilmAudio.shared.position(id) {
                guard owner == id else { break }
                progress = position
                try? await Task.sleep(for: .milliseconds(50))
            }
            if owner == id { stop() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if let owner {
            Task { await FilmAudio.shared.stopMusic(owner) }
        }
        owner = nil
        progress = 0
        playing = nil
    }
}

struct SoundtrackPicker: View {
    @Binding var selection: CinemaScore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var audio = ScoreAudition()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text("Choose the sound of your cinema.")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 4)
                    ForEach(CinemaScore.allCases) { score in
                        row(score)
                    }
                }
                .frame(maxWidth: 570).padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .background {
                LinearGradient(colors: [Color(red: 0.08, green: 0.14, blue: 0.23), Palette.ink],
                               startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            }
            .navigationTitle("Intro soundtrack")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { audio.stop(); dismiss() }.accessibilityIdentifier("soundtrack-done")
                }
            }
            .onChange(of: phase) { if phase != .active { audio.stop() } }
            .onDisappear { audio.stop() }
            .alert("Soundtrack", isPresented: Binding(get: { audio.problem != nil }, set: { if !$0 { audio.problem = nil } })) {
                Button("OK") { audio.problem = nil }
            } message: { Text(audio.problem ?? "") }
        }
        .preferredColorScheme(.dark)
        .tint(Palette.gold)
    }

    private func row(_ score: CinemaScore) -> some View {
        let selected = selection == score
        let live = audio.playing == score
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if score == .silent { audio.stop() }
                selection = score
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(score.title).font(.headline)
                        Spacer(minLength: 4)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(selected ? Palette.gold : .white.opacity(0.31))
                    }
                    Text(score.mood).font(.subheadline).foregroundStyle(.white.opacity(0.87))
                    Text(score.instruments).font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("choose-\(score.id)")
            if score != .silent {
                HStack(spacing: 12) {
                    Button { audio.toggle(score) } label: {
                        Image(systemName: live ? "stop.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold)).offset(x: live ? 0 : 1)
                            .foregroundStyle(live ? Palette.ink : Palette.gold)
                            .frame(width: 39, height: 39)
                            .background(live ? Palette.gold : Palette.gold.opacity(0.13), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .accessibilityLabel((live ? "Stop " : "Play ") + score.title)
                    .accessibilityIdentifier("audition-\(score.id)")
                    ScoreWave(score: score, progress: live ? audio.progress : nil)
                    Text(score.seconds.formatted(.number.precision(.fractionLength(2))) + " s")
                        .font(.caption.monospacedDigit()).foregroundStyle(live ? Palette.gold : .secondary)
                        .fixedSize()
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, score == .silent ? 18 : 10)
        .background(selected ? Palette.gold.opacity(0.087) : .white.opacity(0.058), in: shape)
        .overlay(shape.strokeBorder(selected ? Palette.gold.opacity(0.82) : .white.opacity(0.09), lineWidth: selected ? 1.4 : 1))
        .sensoryFeedback(.selection, trigger: selected) { _, value in value }
    }
}
