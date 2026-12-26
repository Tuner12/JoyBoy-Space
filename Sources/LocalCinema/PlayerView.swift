import LocalCinemaCore
import SwiftUI

struct PlayerView: View {
    @ObservedObject var controller: PlayerController

    /// 选集滑出来时，控件先让开。
    private var chrome: PlayerChrome { controller.panel == .episodes ? .hidden : controller.chrome }
    private static func fade(_ shows: Bool) -> Animation { .easeOut(duration: shows ? 0.18 : 0.3) }

    var body: some View {
        ZStack {
            Color.black
            VideoSurface(surface: controller.surface)
            // 渐变垫在字幕下面，控件出现时字幕才不会变暗。
            shade
            SubtitleOverlay(tracks: controller.tracks, lift: chrome == .hidden ? 0 : controller.timelineIsLow ? 44 : PlayerMetrics.clearance)
            if controller.isLoading || controller.isBuffering, controller.failure == nil { ProgressView().controlSize(.large).tint(.white) }
            if let hint = controller.hint { hintBadge(hint).transition(.opacity) }
            if controller.isBoosting { capsule("forward.fill", "\(PlayerControls.speedText(controller.boostSpeed))x").onTop().allowsHitTesting(false).transition(.opacity) }
            PlayerControls(controller: controller, smallWindow: controller.smallWindow, tracks: controller.tracks, chrome: chrome)
            if controller.isAtEnding, controller.panel == nil { NextButton(isAwake: chrome != .hidden) { controller.playNext() }.transition(.opacity) }
            if let failure = controller.failure { failureCard(failure) }
            if let countdown = controller.countdown, let next = controller.item.next { nextCard(next, countdown) }
            if controller.panel == .episodes, case .episode(let series, let episode) = controller.item {
                EpisodePanel(series: series, current: episode, isPlaying: controller.isPlaying, cursor: controller.episodeCursor, choose: { controller.choose(.episode(series, $0)) }, close: { controller.panel = nil })
                    .transition(.move(edge: .trailing))
            }
        }
        .ignoresSafeArea()
        .animation(Self.fade(chrome != .hidden), value: chrome)
        .animation(.spring(duration: 0.38, bounce: 0), value: controller.panel == .episodes)
        .animation(.easeOut(duration: 0.3), value: controller.isAtEnding)
        .animation(.easeOut(duration: 0.15), value: controller.hint)
        .animation(.easeOut(duration: 0.15), value: controller.isBoosting)
        .onContinuousHover { if case .active(let p) = $0 { controller.pointerMoved(to: p) } else { controller.pointerLeft() } }
        // 从小窗返回时，等它飞回来再进全屏。
        .onAppear { if !controller.smallWindow.isActive { WindowControl.playerAppeared() } }
        .onDisappear { WindowControl.playerDisappeared() }
    }

    private var shade: some View {
        VStack(spacing: 0) {
            if chrome == .full { gradient(110, 0.5, up: false) }
            Spacer(minLength: 0)
            if chrome != .hidden { gradient(controller.timelineIsLow ? 70 : 120, 0.55, up: true) }
        }
        .allowsHitTesting(false)
    }

    private func gradient(_ height: CGFloat, _ depth: Double, up: Bool) -> some View {
        LinearGradient(colors: [.black.opacity(depth), .clear], startPoint: up ? .bottom : .top, endPoint: up ? .top : .bottom).frame(height: height).transition(.opacity)
    }

    /// 左右两侧是方向，上方是状态。
    @ViewBuilder private func hintBadge(_ hint: PlayerController.Hint) -> some View {
        if let edge = hint.edge {
            VStack(spacing: 10) {
                Image(systemName: hint.symbol).font(.system(size: 30, weight: .medium))
                Text(hint.text).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            }
            .frame(width: 130, height: 104)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
            .padding(.horizontal, 110)
            .allowsHitTesting(false)
        } else if let file = hint.file {
            Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { capsule(hint.symbol, hint.text).contentShape(Capsule()) }
                .buttonStyle(.plain).focusable(false).help("在访达中显示").onTop()
        } else { capsule(hint.symbol, hint.text).onTop().allowsHitTesting(false) }
    }

    private func capsule(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 16).frame(height: 38)
            .background(.black.opacity(0.6), in: Capsule())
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
        .padding(.trailing, Theme.margin).padding(.bottom, PlayerMetrics.clearance)
    }
}

/// 片尾一直留在右下角，过一会儿淡下去，不催人。
private struct NextButton: View {
    /// 控件露出来时跟着亮起来。
    let isAwake: Bool
    let action: () -> Void
    @State private var isFresh = true
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.system(size: 13, weight: .bold))
                Text("下一集").font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Color(white: 0.08)).frame(width: 148, height: 44)
            .background(.white, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hovering = $0 }
        .opacity(isFresh || isAwake || hovering ? 0.95 : 0.5)
        .animation(.easeOut(duration: 0.3), value: isFresh || isAwake || hovering)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(.trailing, Theme.margin).padding(.bottom, PlayerMetrics.clearance)
        .task {
            try? await Task.sleep(for: .seconds(5))
            isFresh = false
        }
    }
}

private extension View {
    /// 状态都放在画面正上方。
    func onTop() -> some View { frame(maxHeight: .infinity, alignment: .top).padding(.top, 52) }
}
