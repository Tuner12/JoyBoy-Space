import AVKit
import Combine

/// 小窗播放。用系统的画中画，由它负责窗口、拖动和吸附，这里只管什么时候开、回来还是关掉。
@MainActor
final class SmallWindow: NSObject, ObservableObject {
    static let isSupported = AVPictureInPictureController.isPictureInPictureSupported()

    /// 视频还没载入时为 false。
    @Published private(set) var isPossible = false
    private(set) var isActive = false

    var opened: () -> Void = {}
    /// 点了小窗上的返回。返回 false 表示不需要回到播放页。
    var returned: () -> Bool = { false }
    /// 小窗已经收起，不管是关掉的还是返回的。
    var closed: () -> Void = {}
    var failed: () -> Void = {}

    private let controller: AVPictureInPictureController?
    private var watch: AnyCancellable?
    /// 收起动画还没完时，播放器可能已经放掉了，这里留住它。
    private static var closing: SmallWindow?

    init(layer: AVPlayerLayer) {
        controller = Self.isSupported ? AVPictureInPictureController(playerLayer: layer) : nil
        super.init()
        controller?.delegate = self
        watch = controller?.publisher(for: \.isPictureInPicturePossible).receive(on: DispatchQueue.main).sink { [weak self] in self?.isPossible = $0 }
    }

    func start() { controller?.startPictureInPicture() }

    func stop() {
        if isActive { Self.closing = self }
        controller?.stopPictureInPicture()
    }

    // MARK: 系统的通知，测试时也直接调它们

    func didStart() {
        isActive = true
        opened()
    }

    func restore(_ done: @escaping (Bool) -> Void) {
        let shown = returned()
        // 等播放页排好版，小窗才知道该飞回哪里。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { done(shown) }
    }

    func didStop() {
        isActive = false
        closed()
        if Self.closing === self { Self.closing = nil }
    }
}

extension SmallWindow: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) { MainActor.assumeIsolated { didStart() } }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { MainActor.assumeIsolated { didStop() } }
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) { MainActor.assumeIsolated { failed() } }
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { restore(done) }
    }
}
