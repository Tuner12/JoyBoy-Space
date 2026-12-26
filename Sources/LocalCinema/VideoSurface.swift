import AVFoundation
import SwiftUI

/// 鼠标在画面上做了什么。
@MainActor
protocol SurfaceInput: AnyObject {
    /// 参数是连续点击的次数。用 AppKit 收点击，单击不必为了等双击而延迟。
    func surfaceClicked(_ count: Int)
    /// 按住超过 0.35 秒。返回 false 表示没有反应，松手时仍算一次点击。
    func surfaceHeld() -> Bool
    func surfaceReleased()
    func surfaceRightClicked()
    func surfaceScrolled(_ event: NSEvent)
    func surfaceMagnified(_ event: NSEvent)
}

/// 把播放器自己的画面放进界面。画面同一时间只在一个地方，后放进去的那处拿走它。
struct VideoSurface: NSViewRepresentable {
    let surface: Surface

    final class Surface: NSView {
        let playerLayer = AVPlayerLayer()
        weak var input: SurfaceInput?
        /// 手总会抖一点，移动不超过这么远仍算点击。
        private static let slop: CGFloat = 6
        private var holdTimer: Timer?
        private var pressed: NSEvent?
        private var held = false

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = playerLayer
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = .black
        }
        required init?(coder: NSCoder) { fatalError("不从 nib 加载") }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) { input?.surfaceRightClicked(); return }
            pressed = event
            held = false
            holdTimer?.invalidate()
            let timer = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.pressed != nil { self.held = self.input?.surfaceHeld() ?? false } }
            }
            // 按着鼠标时事件循环处在跟踪模式，要用 common 才会触发。
            RunLoop.main.add(timer, forMode: .common)
            holdTimer = timer
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = pressed, !held, hypot(event.locationInWindow.x - down.locationInWindow.x, event.locationInWindow.y - down.locationInWindow.y) > Self.slop else { return }
            // 拖起来就不是点击了。窗口接手以后收不到松手的消息，所以先清干净。
            holdTimer?.invalidate()
            pressed = nil
            if let window, !window.styleMask.contains(.fullScreen) { window.performDrag(with: down) }
        }

        override func mouseUp(with event: NSEvent) {
            holdTimer?.invalidate()
            guard pressed != nil else { return }
            pressed = nil
            if held { input?.surfaceReleased() } else if bounds.contains(convert(event.locationInWindow, from: nil)) { input?.surfaceClicked(max(1, event.clickCount)) }
            held = false
        }

        override func rightMouseDown(with event: NSEvent) { input?.surfaceRightClicked() }
        override func scrollWheel(with event: NSEvent) { input?.surfaceScrolled(event) }
        override func magnify(with event: NSEvent) { input?.surfaceMagnified(event) }
    }

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        surface.frame = holder.bounds
        surface.autoresizingMask = [.width, .height]
        holder.addSubview(surface)
        return holder
    }
    func updateNSView(_ holder: NSView, context: Context) {}
    static func dismantleNSView(_ holder: NSView, coordinator: ()) { holder.subviews.forEach { $0.removeFromSuperview() } }
}
