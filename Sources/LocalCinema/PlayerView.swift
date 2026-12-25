import AVFoundation
import LocalCinemaCore
import SwiftUI

struct PlayerView: View {
    @ObservedObject var controller: PlayerController

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(player: controller.player, onClick: { clicks in
                if controller.showsSpeeds { controller.showsSpeeds = false; return }
                // 双击的第一下已经切换过暂停，第二下切回来，再进出全屏。
                if clicks <= 2 { controller.togglePlay(from: "点击画面") }
                if clicks == 2 { controller.toggleFullScreen() }
            }, onHold: { controller.beginBoost() }, onRelease: { controller.endBoost() })
            if controller.isLoading || controller.isBuffering, controller.failure == nil { ProgressView().controlSize(.large).tint(.white) }
            if let hint = controller.hint {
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
            if controller.isBoosting { boostBadge.transition(.opacity) }
            if controller.controlsVisible { controls.transition(.opacity) }
            if let failure = controller.failure { failureCard(failure) }
            if let countdown = controller.countdown, let next = controller.item.next { nextCard(next, countdown) }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.2), value: controller.controlsVisible)
        .animation(.easeOut(duration: 0.15), value: controller.hint)
        .animation(.easeOut(duration: 0.15), value: controller.isBoosting)
        .onContinuousHover { if case .active = $0 { controller.showControls() } }
        .onAppear { WindowControl.playerAppeared() }
        .onDisappear { WindowControl.playerDisappeared() }
    }

    private var boostBadge: some View {
        Label("\(Self.speedText(controller.boostSpeed)) 倍速播放中", systemImage: "forward.fill")
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 16).frame(height: 38)
            .background(.black.opacity(0.6), in: Capsule())
            .frame(maxHeight: .infinity, alignment: .top).padding(.top, 52)
            .allowsHitTesting(false)
    }

    /// 2、1.5、0.75：整数不带小数点。
    static func speedText(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }

    private var speedButton: some View {
        Button { controller.showsSpeeds.toggle() } label: {
            Text(controller.speed == 1 ? "倍速" : Self.speedText(controller.speed) + "x")
                .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .foregroundStyle(controller.speed == 1 ? .white : Theme.accent)
                .frame(width: 48, height: 35).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).help("播放速度").accessibilityLabel("播放速度，现在是 \(Self.speedText(controller.speed)) 倍")
        .overlay(alignment: .bottom) {
            if controller.showsSpeeds {
                VStack(spacing: 2) {
                    ForEach(PlayerController.speeds, id: \.self) { value in
                        SpeedRow(text: (value == 1 ? "1.0" : Self.speedText(value)) + "x", selected: value == controller.speed) {
                            controller.setSpeed(value)
                            controller.showsSpeeds = false
                        }
                    }
                }
                .padding(6)
                .background(Color(white: 0.1).opacity(0.96), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .fixedSize()
                // 浮在按钮上方，也要越过进度条，否则会挡住拖动。
                .padding(.bottom, 82)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                iconButton("chevron.left", "退出播放", size: 19) { controller.exit() }
                VStack(alignment: .leading, spacing: 4) {
                    Text(controller.item.title).font(.system(size: 20, weight: .bold))
                    if let sub = controller.item.subtitle { Text(sub).font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)) }
                }
                Spacer()
            }
            .onHover { controller.pointerOverControls = $0 }
            .padding(.leading, 40).padding(.trailing, 40).padding(.top, 44).padding(.bottom, 60)
            .background { LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
            Spacer()
            VStack(spacing: 6) {
                Scrubber(controller: controller)
                ZStack {
                    HStack {
                        Text(Format.clock(controller.position)).frame(width: 90, alignment: .leading)
                        Spacer()
                        Text("−" + Format.clock(controller.duration - controller.position)).frame(width: 90, alignment: .trailing)
                    }
                    .font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: 30) {
                        iconButton("gobackward.10", "快退 10 秒", size: 24) { controller.skip(-10) }
                        iconButton(controller.isPlaying ? "pause.fill" : "play.fill", controller.isPlaying ? "暂停" : "播放", size: 34) { controller.togglePlay() }
                        iconButton("goforward.10", "快进 10 秒", size: 24) { controller.skip(10) }
                    }
                    HStack(spacing: 14) {
                        Spacer()
                        // 电影没有下一集；剧集总是显示，最后一集时变灰。
                        if case .episode = controller.item {
                            let next = controller.item.next
                            iconButton("forward.end.fill", "下一集", size: 17) { controller.playNext() }
                                .disabled(next == nil).opacity(next == nil ? 0.32 : 1)
                        }
                        speedButton
                        iconButton(controller.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", controller.volume == 0 ? "取消静音" : "静音", size: 15) { controller.toggleMute() }
                        Slider(value: Binding(get: { controller.volume }, set: { controller.setVolume($0) }), in: 0...1).controlSize(.small).tint(.white).frame(width: 110).accessibilityLabel("音量")
                        iconButton("arrow.up.left.and.arrow.down.right", "切换全屏", size: 15) { controller.toggleFullScreen() }
                    }
                    .padding(.trailing, 100)
                }
            }
            // 点在按钮之间的空隙里，不要变成点画面暂停。放在背景里，才不会截掉往上弹出的倍速列表。
            .background { Color.clear.contentShape(Rectangle()).onTapGesture { controller.showsSpeeds = false } }
            .onHover { controller.pointerOverControls = $0 }
            .padding(.horizontal, 44).padding(.bottom, 34).padding(.top, 90)
            .background { LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
        }
    }

    private func iconButton(_ symbol: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: size + 20, height: size + 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).focusable(false).help(label).accessibilityLabel(label)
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
        .padding(.trailing, 48).padding(.bottom, 130)
    }
}

private struct SpeedRow: View {
    let text: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 14, weight: selected ? .bold : .medium)).monospacedDigit()
                .foregroundStyle(selected ? Theme.accent : .white)
                .frame(width: 76, height: 32)
                .background(.white.opacity(hovering ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer
    /// 参数是连续点击的次数。用 AppKit 收点击，单击不必为了等双击而延迟。
    let onClick: (Int) -> Void
    /// 按住超过 0.35 秒。返回 false 表示没有反应，松手时仍算一次点击。
    let onHold: () -> Bool
    let onRelease: () -> Void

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

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: Surface, context: Context) {
        view.playerLayer.player = player
        view.onClick = onClick
        view.onHold = onHold
        view.onRelease = onRelease
    }
    static func dismantleNSView(_ view: Surface, coordinator: ()) { view.playerLayer.player = nil }
}
