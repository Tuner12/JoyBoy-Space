import AVFoundation
import LocalCinemaCore
import SwiftUI

struct PlayerView: View {
    @ObservedObject var controller: PlayerController

    /// 选集滑出来时，控件先让开。
    private var showsControls: Bool { controller.controlsVisible && controller.panel != .episodes }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(surface: controller.surface, onClick: { clicks in
                if controller.panel != nil { controller.panel = nil; return }
                // 双击的第一下已经切换过暂停，第二下切回来，再进出全屏。
                if clicks <= 2 { controller.togglePlay(from: "点击画面") }
                if clicks == 2 { controller.toggleFullScreen() }
            }, onHold: { controller.beginBoost() }, onRelease: { controller.endBoost() })
            // 渐变垫在字幕下面，控件出现时字幕才不会变暗。
            if showsControls { shade.transition(.opacity) }
            SubtitleOverlay(tracks: controller.tracks, lift: showsControls ? PlayerControls.height : 0)
            if controller.isLoading || controller.isBuffering, controller.failure == nil { ProgressView().controlSize(.large).tint(.white) }
            if let hint = controller.hint { hintBadge(hint) }
            if controller.isBoosting { boostBadge.transition(.opacity) }
            PlayerControls(controller: controller, smallWindow: controller.smallWindow, tracks: controller.tracks, isVisible: showsControls)
            if let failure = controller.failure { failureCard(failure) }
            if let countdown = controller.countdown, let next = controller.item.next { nextCard(next, countdown) }
            if controller.panel == .episodes, case .episode(let series, let episode) = controller.item {
                EpisodePanel(series: series, current: episode, isPlaying: controller.isPlaying, choose: { controller.choose(.episode(series, $0)) }, close: { controller.panel = nil })
                    .transition(.move(edge: .trailing))
            }
        }
        .ignoresSafeArea()
        .animation(.spring(duration: 0.3, bounce: 0), value: showsControls)
        .animation(.spring(duration: 0.38, bounce: 0), value: controller.panel == .episodes)
        .animation(.easeOut(duration: 0.15), value: controller.hint)
        .animation(.easeOut(duration: 0.15), value: controller.isBoosting)
        .onContinuousHover { if case .active = $0 { controller.showControls() } }
        // 从小窗返回时，等它飞回来再进全屏。
        .onAppear { if !controller.smallWindow.isActive { WindowControl.playerAppeared() } }
        .onDisappear { WindowControl.playerDisappeared() }
    }

    private var shade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom).frame(height: 150)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom).frame(height: PlayerControls.height + 80)
        }
        .allowsHitTesting(false)
    }

    private func hintBadge(_ hint: PlayerController.Hint) -> some View {
        VStack(spacing: 10) {
            Image(systemName: hint.symbol).font(.system(size: 34, weight: .medium))
            Text(hint.text).font(.system(size: 16, weight: .semibold)).monospacedDigit()
        }
        .frame(width: 150, height: 120)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: .infinity, alignment: hint.edge == .leading ? .leading : hint.edge == .trailing ? .trailing : .center)
        .padding(.horizontal, 120)
        .allowsHitTesting(false)
    }

    private var boostBadge: some View {
        Label("\(PlayerControls.speedText(controller.boostSpeed)) 倍速播放中", systemImage: "forward.fill")
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 16).frame(height: 38)
            .background(.black.opacity(0.6), in: Capsule())
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 52)
            .allowsHitTesting(false)
    }

    private func failureCard(_ failure: Notice) -> some View {
        VStack(spacing: 14) {
            Image(systemName: failure.symbol).font(.system(size: 40)).foregroundStyle(Theme.accent)
            Text(failure.title).font(.system(size: 22, weight: .bold))
            Button("重试") { controller.retry() }.buttonStyle(GlassButtonStyle()).frame(width: 140).padding(.top, 8)
        }
        .padding(34).frame(maxWidth: 520)
        .background(Color(white: 0.1).opacity(0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func nextCard(_ next: PlayItem, _ seconds: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .episode(_, let e) = next { Artwork(request: .thumbnail(e)).frame(width: 340, height: 191).clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)) }
            VStack(alignment: .leading, spacing: 4) {
                Text("\(seconds) 秒后播放下一集").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).monospacedDigit()
                Text(next.subtitle ?? next.title).font(.system(size: 17, weight: .semibold))
            }
            HStack(spacing: 10) {
                Button { controller.playNext() } label: { Label("立即播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle())
                Button("不看了") { controller.exit() }.buttonStyle(GlassButtonStyle(height: 52)).frame(width: 110)
            }
            .frame(width: 340)
        }
        .padding(20)
        .background(Color(white: 0.1).opacity(0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, Theme.margin).padding(.bottom, PlayerControls.height + 8)
    }
}

/// 把播放器自己的画面放进界面。画面同一时间只在一个地方，后放进去的那处拿走它。
struct VideoSurface: NSViewRepresentable {
    let surface: Surface
    /// 参数是连续点击的次数。用 AppKit 收点击，单击不必为了等双击而延迟。
    var onClick: (Int) -> Void = { _ in }
    /// 按住超过 0.35 秒。返回 false 表示没有反应，松手时仍算一次点击。
    var onHold: () -> Bool = { false }
    var onRelease: () -> Void = {}

    final class Surface: NSView {
        let playerLayer = AVPlayerLayer()
        var onClick: ((Int) -> Void)?
        var onHold: (() -> Bool)?
        var onRelease: (() -> Void)?
        private var holdTimer: Timer?
        private var pressed = false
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
            pressed = true
            held = false
            holdTimer?.invalidate()
            let timer = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.pressed { self.held = self.onHold?() ?? false } }
            }
            // 按着鼠标时事件循环处在跟踪模式，要用 common 才会触发。
            RunLoop.main.add(timer, forMode: .common)
            holdTimer = timer
        }

        override func mouseUp(with event: NSEvent) {
            holdTimer?.invalidate()
            guard pressed else { return }
            pressed = false
            if held { onRelease?() } else if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?(max(1, event.clickCount)) }
            held = false
        }
    }

    func makeNSView(context: Context) -> NSView {
        let holder = NSView()
        surface.frame = holder.bounds
        surface.autoresizingMask = [.width, .height]
        holder.addSubview(surface)
        updateNSView(holder, context: context)
        return holder
    }
    func updateNSView(_ holder: NSView, context: Context) {
        guard surface.superview === holder else { return }
        surface.onClick = onClick
        surface.onHold = onHold
        surface.onRelease = onRelease
    }
    static func dismantleNSView(_ holder: NSView, coordinator: ()) { holder.subviews.forEach { $0.removeFromSuperview() } }
}
