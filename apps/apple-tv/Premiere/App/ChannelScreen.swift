import AVKit
import SwiftUI

/// AVKit owns scrubbing, full-screen and PiP across every item replacement.
struct ChannelScreen: UIViewControllerRepresentable {
    let broadcast: ChannelPlayer
    let privacy: Bool

    func makeCoordinator() -> Coordinator { Coordinator(broadcast) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = broadcast.player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        controller.allowsVideoFrameAnalysis = false
        controller.delegate = context.coordinator
        controller.view.accessibilityIdentifier = "tv-player"
        context.coordinator.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        context.coordinator.privacy = privacy
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        controller.delegate = nil
        controller.player = nil
        coordinator.controller = nil
        let broadcast = coordinator.broadcast
        if broadcast.pictureInPicture || broadcast.fullScreen {
            Task { @MainActor in
                broadcast.pictureInPicture = false
                broadcast.fullScreen = false
            }
        }
        coordinator.cover.removeFromSuperview()
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
        weak var controller: AVPlayerViewController?
        let broadcast: ChannelPlayer
        let cover = UIView()
        var privacy = true

        init(_ broadcast: ChannelPlayer) {
            self.broadcast = broadcast
            super.init()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(obscure),
                               name: UIApplication.willResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(reveal),
                               name: UIApplication.didBecomeActiveNotification, object: nil)
        }

        @objc private func obscure() {
            guard privacy, let view = controller?.view else { return }
            cover.backgroundColor = .black
            cover.frame = view.bounds
            cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(cover)
        }
        @objc private func reveal() { cover.removeFromSuperview() }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            broadcast.fullScreen = true
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                self?.broadcast.fullScreen = !context.isCancelled
            }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                self?.broadcast.fullScreen = context.isCancelled
            }
        }

        func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            broadcast.pictureInPicture = true
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  failedToStartPictureInPictureWithError error: any Error) {
            broadcast.pictureInPicture = false
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            broadcast.pictureInPicture = false
        }

        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
            _ playerViewController: AVPlayerViewController
        ) -> Bool { false }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler handler: @escaping (Bool) -> Void) {
            handler(broadcast.phase == .ready || broadcast.phase == .loading)
        }
    }
}
