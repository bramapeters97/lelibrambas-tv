import AVFoundation
import AVKit
import Combine
import LeliBrambasCore
import SwiftUI

// Serialize activation and teardown away from the UI thread, including on iOS 18.
// A late dismissal must not deactivate the next film's audio session.
actor FilmAudio {
    static let shared = FilmAudio()
    private var current: UUID?
    private var scoreOwner: UUID?
    private var music: AVAudioPlayer?

    // Music and video share the same serial owner. Film or channel playback
    // always wins, including during preparation, PiP and a rapid preview switch.
    func startMusic(_ url: URL, owner: UUID, muted: Bool, shortIntro: Bool = false) async -> Bool {
        guard current == nil, !Task.isCancelled else { return false }
        if let prior = scoreOwner { await stopMusic(prior) }
        guard current == nil, scoreOwner == nil, !Task.isCancelled else { return false }
        do {
            let sound = try AVAudioPlayer(contentsOf: url)
            guard sound.duration.isFinite, sound.duration > 0 else { return false }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            music = sound
            scoreOwner = owner
            sound.volume = muted ? 0 : 0.68
            guard sound.prepareToPlay(), !Task.isCancelled, sound.play() else {
                endMusic(owner)
                return false
            }
            if shortIntro && sound.duration > 3.42 {
                Task {
                    try? await Task.sleep(for: .milliseconds(2560))
                    if scoreOwner == owner { music?.setVolume(0, fadeDuration: 0.80) }
                }
            }
            return true
        } catch { endMusic(owner); return false }
    }

    func position(_ owner: UUID) -> Double? {
        guard scoreOwner == owner, let music, music.isPlaying else { return nil }
        return music.currentTime / music.duration
    }

    func stopMusic(_ owner: UUID) async {
        guard scoreOwner == owner else { return }
        if music?.isPlaying == true {
            music?.setVolume(0, fadeDuration: 0.065)
            try? await Task.sleep(for: .milliseconds(74))
        }
        endMusic(owner)
    }

    private func endMusic(_ owner: UUID) {
        guard scoreOwner == owner else { return }
        music?.stop()
        music = nil
        scoreOwner = nil
        if current == nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func activate(for owner: UUID) throws {
        if let scoreOwner { endMusic(scoreOwner) }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback)
        try session.setActive(true)
        current = owner
    }

    func release(_ owner: UUID) {
        guard current == owner else { return }
        current = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct PlayerScreen: View {
    let item: MediaItem
    let url: URL
    let startAt: Double
    let useCellular: Bool
    var privacyScreen = true
    let save: @MainActor (Double, Double?, Bool) -> Void

    @Environment(Downloads.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var retryPosition: Double?
    @State private var failed = false
    @State private var playing = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if failed {
                ContentUnavailableView {
                    Label("Playback interrupted", systemImage: "play.slash")
                } description: {
                    Text(useCellular
                         ? "Check your connection and try again. The film may be temporarily unavailable."
                         : "Check your Wi-Fi connection or try again later. Cellular streaming is off.")
                } actions: {
                    Button("Try Again") { failed = false }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .foregroundStyle(.black)
                        .accessibilityIdentifier("player-retry")
                }
            } else {
                FullScreenFilm(
                    url: url, startAt: retryPosition ?? startAt, useCellular: useCellular,
                    privacyScreen: privacyScreen, film: item, downloads: downloads, save: save,
                    onStart: { playing = true },
                    onClose: { dismiss() },
                    onFailure: { position in
                        retryPosition = position
                        failed = true
                        playing = false
                    }
                )
                .ignoresSafeArea()

                if !playing {
                    ProgressView("Preparing \(item.title)…")
                        .multilineTextAlignment(.center)
                        .padding(32)
                        .tint(.white)
                        .accessibilityIdentifier("player-loading")
                }
            }
        }
        .safeAreaInset(edge: .top, alignment: .leading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel("Close film")
            .accessibilityIdentifier("player-close")
            .padding(.horizontal)
            .opacity(playing ? 0 : 1)
        }
        .overlay {
            if privacyScreen && scenePhase != .active { Color.black.ignoresSafeArea() }
        }
        .preferredColorScheme(.dark)
    }
}

// Present the actual AVKit controller modally. Its native close, scrub, audio, AirPlay
// and PiP controls then share the same fullscreen lifecycle and auto-hide together.
private struct FullScreenFilm: UIViewControllerRepresentable {
    let url: URL
    let startAt: Double
    let useCellular: Bool
    let privacyScreen: Bool
    let film: MediaItem
    let downloads: Downloads
    let save: @MainActor (Double, Double?, Bool) -> Void
    let onStart: @MainActor () -> Void
    let onClose: @MainActor () -> Void
    let onFailure: @MainActor (Double) -> Void

    func makeUIViewController(context: Context) -> Host { Host(self) }
    func updateUIViewController(_ controller: Host, context: Context) {}

    static func dismantleUIViewController(_ controller: Host, coordinator: ()) {
        controller.stop()
    }

    final class Host: UIViewController, @MainActor AVPlayerViewControllerDelegate, UIGestureRecognizerDelegate {
        private enum Phase { case idle, loading, seeking, prepared, presenting, stopped }

        private let request: FullScreenFilm
        private let player = AVPlayer()
        private let screen = AVPlayerViewController()
        private let privacyCover = UIView()
        private var transfer: UIHostingController<PlayingTransfer>?
        private var concealTransfer: Task<Void, Never>?
        private var phase = Phase.idle
        private var position: Double
        private var observers = Set<AnyCancellable>()
        private var periodicObserver: Any?
        private var timeout: Task<Void, Never>?
        private let audioID = UUID()
        private var activation: Task<Void, Never>?

        init(_ request: FullScreenFilm) {
            self.request = request
            position = request.startAt.isFinite ? max(0, request.startAt) : 0
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            switch phase {
            case .idle:
                load()
            case .presenting where presentedViewController == nil:
                // The user dismissed the native player, including an interactive swipe.
                stop()
                request.onClose()
            default:
                break
            }
        }

        private func load() {
            phase = .loading
            let asset = AVURLAsset(url: request.url, options: [
                AVURLAssetAllowsCellularAccessKey: request.useCellular
            ])
            let item = AVPlayerItem(asset: asset)
            player.allowsExternalPlayback = true
            player.replaceCurrentItem(with: item)
            watchForTimeout()
            item.publisher(for: \.status, options: [.initial, .new])
                .sink { @Sendable [weak self] _ in
                    Task { @MainActor in self?.checkStatus() }
                }.store(in: &observers)
            player.publisher(for: \.timeControlStatus)
                .sink { @Sendable [weak self] _ in
                    Task { @MainActor in self?.checkTransport() }
                }.store(in: &observers)
            let center = NotificationCenter.default
            center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
                .sink { @Sendable [weak self] _ in
                    Task { @MainActor in self?.finish(failed: true) }
                }.store(in: &observers)
            center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                .sink { @Sendable [weak self] _ in
                    Task { @MainActor in self?.finish(failed: false) }
                }.store(in: &observers)
            center.addObserver(self, selector: #selector(obscure), name: UIApplication.willResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(activate), name: UIApplication.didBecomeActiveNotification, object: nil)
            periodicObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 5, preferredTimescale: 600), queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.checkpoint() }
            }
        }

        @objc private func obscure() {
            // Cover the presented UI before iOS takes its app-switcher snapshot.
            // The system PiP window and its video output remain untouched.
            if request.privacyScreen, phase == .presenting {
                privacyCover.backgroundColor = .black
                privacyCover.frame = screen.view.bounds
                privacyCover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                screen.view.addSubview(privacyCover)
            }
            checkpoint()
        }

        @objc private func activate() {
            privacyCover.removeFromSuperview()
            if phase == .prepared { showPlayer() }
        }

        private func checkStatus() {
            guard phase != .stopped, let item = player.currentItem else { return }
            if item.status == .failed {
                finish(failed: true)
                return
            }
            guard phase == .loading, item.status == .readyToPlay else { return }
            phase = .seeking
            if let duration { position = min(position, max(0, duration - 1)) }
            guard position > 0 else {
                showPlayer()
                return
            }
            let target = CMTime(seconds: position, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] arrived in
                Task { @MainActor in
                    guard let self, self.phase == .seeking else { return }
                    if arrived { self.showPlayer() } else { self.finish(failed: true) }
                }
            }
        }

        private func showPlayer() {
            timeout?.cancel()
            guard UIApplication.shared.applicationState == .active else {
                phase = .prepared
                return
            }
            guard activation == nil else { return }
            activation = Task { [weak self, audioID] in
                do {
                    try Task.checkCancellation()
                    try await FilmAudio.shared.activate(for: audioID)
                    guard let self, self.phase != .stopped else {
                        await FilmAudio.shared.release(audioID)
                        return
                    }
                    self.activation = nil
                    if UIApplication.shared.applicationState == .active {
                        self.presentFilm()
                    } else {
                        self.phase = .prepared
                        await FilmAudio.shared.release(audioID)
                    }
                } catch {
                    self?.finish(failed: true)
                }
            }
        }

        private func presentFilm() {
            phase = .presenting
            screen.modalPresentationStyle = .fullScreen
            screen.player = player
            screen.delegate = self
            screen.allowsPictureInPicturePlayback = true
            screen.allowsVideoFrameAnalysis = false
            screen.view.accessibilityIdentifier = "player-screen"
            #if DEBUG
            if request.url.isFileURL, !request.url.path.hasPrefix(Bundle.main.bundlePath) {
                screen.view.accessibilityValue = "Local copy"
            }
            #endif
            addTransferControl()
            present(screen, animated: false) { [weak self] in
                guard let self, self.phase == .presenting else { return }
                self.request.onStart()
                self.player.play()
            }
        }

        // AVKit's transportBarCustomMenuItems is tvOS-only. Keep our affordance
        // below the native top row and above the transport, with no hit-testing
        // outside its bounds. A tap can bring it back without pausing playback.
        private func addTransferControl() {
            guard request.downloads.unsupportedReason(for: request.film) == nil,
                  request.downloads.state(for: request.film) != .ready else { return }
            let host = UIHostingController(rootView: PlayingTransfer(item: request.film, downloads: request.downloads))
            screen.addChild(host)
            host.view.backgroundColor = .clear
            host.view.translatesAutoresizingMaskIntoConstraints = false
            screen.view.addSubview(host.view)
            let safe = screen.view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                host.view.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
                host.view.topAnchor.constraint(equalTo: safe.topAnchor, constant: 64),
                host.view.widthAnchor.constraint(equalToConstant: 48),
                host.view.heightAnchor.constraint(equalToConstant: 48)
            ])
            host.didMove(toParent: screen)
            transfer = host
            let tap = UITapGestureRecognizer(target: self, action: #selector(revealTransfer))
            tap.delegate = self
            tap.cancelsTouchesInView = false
            screen.view.addGestureRecognizer(tap)
            revealTransfer()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        @objc private func revealTransfer() {
            concealTransfer?.cancel()
            transfer?.view.alpha = 1
            guard !UIAccessibility.isVoiceOverRunning else { return }
            concealTransfer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.22) {
                    self?.transfer?.view.alpha = 0
                }
            }
        }

        private func checkTransport() {
            guard phase == .presenting else { return }
            timeout?.cancel()
            switch player.timeControlStatus {
            case .paused: checkpoint()
            case .waitingToPlayAtSpecifiedRate: watchForTimeout()
            default: break
            }
        }

        private func watchForTimeout() {
            timeout?.cancel()
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                self?.finish(failed: true)
            }
        }

        private var duration: Double? {
            guard let seconds = player.currentItem?.duration.seconds,
                  seconds.isFinite, seconds > 0 else { return nil }
            return seconds
        }

        private func checkpoint(completed: Bool = false) {
            // Ignore zero-time KVO callbacks during preparation and the initial seek.
            guard phase == .presenting else { return }
            let current = player.currentTime().seconds
            if current.isFinite, current >= 0 { position = current }
            if completed, let duration { position = duration }
            guard position > 0 || completed else { return }
            request.save(position, duration, completed)
        }

        private func finish(failed: Bool) {
            guard phase != .stopped else { return }
            stop(completed: !failed)
            let complete = { [request, position] in
                if failed { request.onFailure(position) } else { request.onClose() }
            }
            if presentedViewController === screen {
                dismiss(animated: false, completion: complete)
            } else {
                complete()
            }
        }

        func stop(completed: Bool = false) {
            guard phase != .stopped else { return }
            checkpoint(completed: completed)
            phase = .stopped
            timeout?.cancel()
            concealTransfer?.cancel()
            transfer?.willMove(toParent: nil)
            transfer?.view.removeFromSuperview()
            transfer?.removeFromParent()
            transfer = nil
            observers.removeAll()
            NotificationCenter.default.removeObserver(self)
            privacyCover.removeFromSuperview()
            if let periodicObserver { player.removeTimeObserver(periodicObserver) }
            periodicObserver = nil
            screen.delegate = nil
            player.pause()
            screen.player = nil
            player.replaceCurrentItem(with: nil)
            activation?.cancel()
            Task { [audioID] in await FilmAudio.shared.release(audioID) }
        }

        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
            _ playerViewController: AVPlayerViewController
        ) -> Bool {
            false
        }

        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(phase == .presenting && presentedViewController === playerViewController)
        }
    }
}

private struct PlayingTransfer: View {
    let item: MediaItem
    let downloads: Downloads
    var body: some View {
        let state = downloads.state(for: item)
        let active = state?.inFlight == true
        Button {
            if state == .paused { downloads.resume(item) }
            else if active { downloads.cancel(item) }
            else { downloads.start(item) }
        } label: {
            Image(systemName: state == .ready ? "checkmark" : state == .paused ? "play.fill"
                  : active ? "stop.fill" : "arrow.down.to.line")
                .font(.headline).frame(width: 46, height: 46)
                .foregroundStyle(.white).background(.black.opacity(0.65), in: Circle())
        }
        .disabled(state == .ready)
        .accessibilityLabel(state == .ready ? "Downloaded" : state == .paused ? "Resume download"
                            : active ? "Cancel download" : "Download")
        .accessibilityIdentifier("player-download")
    }
}
