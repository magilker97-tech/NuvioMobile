import UIKit

/// Extended (non-mirrored) external display support.
///
/// iPadOS creates a `.windowExternalDisplayNonInteractive` scene when a monitor is connected
/// (USB-C/HDMI, AirPlay) and the app registers a configuration for that role — see
/// `OrientationLockAppDelegate.application(_:configurationForConnecting:options:)`.
/// That scene hosts a black, UI-free window. While it exists, the single MPV instance's
/// `CAMetalLayer` is re-parented into that window: the VkSurface/swapchain stays bound to the
/// same layer, so playback, audio, subtitles and decoding continue untouched. Only the layer's
/// `contentsScale`/`drawableSize` change, which mpv's MoltenVK context picks up as a swapchain resize.
final class ExternalDisplayCoordinator {
    static let shared = ExternalDisplayCoordinator()

    private weak var host: ExternalDisplayViewController?
    private weak var player: MPVPlayerViewController?

    private init() {}

    /// True while an external display scene is connected and its window exists.
    var isDisplayConnected: Bool { host != nil }

    func displayConnected(_ host: ExternalDisplayViewController) {
        dispatchPrecondition(condition: .onQueue(.main))
        self.host = host
        player?.setExternalDisplayHost(host)
    }

    func displayDisconnected(_ host: ExternalDisplayViewController) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard self.host === host else { return }
        self.host = nil
        player?.setExternalDisplayHost(nil)
    }

    func register(_ player: MPVPlayerViewController) {
        dispatchPrecondition(condition: .onQueue(.main))
        if let current = self.player, current !== player {
            current.setExternalDisplayHost(nil)
        }
        self.player = player
        player.setExternalDisplayHost(host)
    }

    func unregister(_ player: MPVPlayerViewController) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard self.player === player else { return }
        player.setExternalDisplayHost(nil)
        self.player = nil
    }
}

/// Root controller of the external display window: a plain black surface, no app UI.
final class ExternalDisplayViewController: UIViewController {
    /// Called on every layout pass (connect, resolution change, rotation of the scene).
    var onLayout: (() -> Void)?

    override func loadView() {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.layer.masksToBounds = true
        self.view = view
    }

    /// Pixel density of the external screen (1.0 for most HDMI monitors, may be higher for 4K modes).
    var screenScale: CGFloat {
        view.window?.windowScene?.screen.nativeScale ?? traitCollection.displayScale
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        onLayout?()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.onLayout?()
        }
    }
}

final class ExternalDisplaySceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let controller = ExternalDisplayViewController()
        let window = UIWindow(windowScene: windowScene)
        window.backgroundColor = .black
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
        controller.loadViewIfNeeded()
        ExternalDisplayCoordinator.shared.displayConnected(controller)
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        didUpdate previousCoordinateSpace: UICoordinateSpace,
        interfaceOrientation previousInterfaceOrientation: UIInterfaceOrientation,
        traitCollection previousTraitCollection: UITraitCollection
    ) {
        // Monitor mode/resolution or scale changed.
        window?.rootViewController?.view.setNeedsLayout()
        (window?.rootViewController as? ExternalDisplayViewController)?.onLayout?()
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        if let controller = window?.rootViewController as? ExternalDisplayViewController {
            ExternalDisplayCoordinator.shared.displayDisconnected(controller)
        }
        window?.isHidden = true
        window = nil
    }
}
