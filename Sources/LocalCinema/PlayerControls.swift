import LocalCinemaCore
import SwiftUI

/// 盖在画面上的控件：上面片名，下面进度条和一排按钮。
struct PlayerControls: View {
    @ObservedObject var controller: PlayerController
    @ObservedObject var smallWindow: SmallWindow
    @ObservedObject var tracks: PlayerTracks
    let isVisible: Bool

    /// 从窗口底边到进度条上沿，字幕和“下一集”要让开这么高。
    static let height: CGFloat = 134
    private static let rowHeight: CGFloat = 60

    /// 2、1.5、0.75：整数不带小数点。
    static func speedText(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        VStack(spacing: 0) {
            if isVisible { top.transition(.offset(y: -14).combined(with: .opacity)) }
            Spacer(minLength: 0)
            if isVisible { bottom.transition(.offset(y: 14).combined(with: .opacity)) }
        }
    }

    private var top: some View {
        HStack(alignment: .center, spacing: 10) {
            icon("chevron.left", "退出播放", size: 19) { controller.exit() }
            VStack(alignment: .leading, spacing: 4) {
                Text(controller.item.title).font(.system(size: 20, weight: .bold))
                if let sub = controller.item.subtitle { Text(sub).font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)) }
            }
            Spacer()
        }
        .onHover { controller.pointerOverControls = $0 }
        .padding(.horizontal, Theme.margin - 12).padding(.top, 44)
    }

    private var bottom: some View {
        VStack(spacing: 4) {
            HStack(spacing: 16) {
                clock(Format.clock(controller.position), alignment: .leading)
                Scrubber(controller: controller)
                clock("−" + Format.clock(controller.duration - controller.position), alignment: .trailing)
            }
            ZStack {
                VolumeControl(volume: controller.volume, toggle: { controller.toggleMute() }, set: { controller.setVolume($0) })
                    .padding(.leading, -11).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 18) {
                    icon("gobackward.10", "快退 10 秒", size: 23, frame: 48) { controller.skip(-10) }
                    icon(controller.isPlaying ? "pause.fill" : "play.fill", controller.isPlaying ? "暂停" : "播放", size: 34, frame: 60) { controller.togglePlay() }
                    icon("goforward.10", "快进 10 秒", size: 23, frame: 48) { controller.skip(10) }
                }
                tools.padding(.trailing, -11).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: Self.rowHeight)
        }
        // 点在按钮之间的空隙里，不要变成点画面暂停。放在背景里，才不会截掉往上弹出的列表。
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { controller.panel = nil } }
        .onHover { controller.pointerOverControls = $0 }
        .padding(.horizontal, Theme.margin).padding(.bottom, 26)
        .animation(.spring(duration: 0.26, bounce: 0), value: controller.panel)
    }

    /// 按总时长的位数定宽，走时进度条的两端不会晃。
    private func clock(_ text: String, alignment: Alignment) -> some View {
        Text((alignment == .trailing ? "−" : "") + Format.clock(controller.duration)).hidden()
            .overlay(alignment: alignment) { Text(text).fixedSize().foregroundStyle(.white.opacity(0.85)) }
            .font(.system(size: 14, weight: .medium)).monospacedDigit()
    }

    private var tools: some View {
        HStack(spacing: 2) {
            // 电影没有这两个；剧集总是显示，最后一集时“下一集”变灰。
            if case .episode = controller.item {
                icon("forward.end.fill", "下一集") { controller.playNext() }.modifier(Dimmed(controller.item.next == nil))
                icon("list.bullet", "选集") { controller.panel = .episodes }
            }
            if !tracks.isEmpty {
                icon("captions.bubble.fill", "字幕和音轨", on: controller.panel == .tracks) { toggle(.tracks) }.modifier(Popup(isOpen: controller.panel == .tracks) { TrackMenu(tracks: tracks) })
            }
            Button { toggle(.speeds) } label: {
                Text(controller.speed == 1 ? "倍速" : Self.speedText(controller.speed) + "x")
                    .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(controller.speed == 1 ? .white : Theme.accent)
                    .frame(width: 50, height: 40)
            }
            .buttonStyle(PlayerIconStyle(on: controller.panel == .speeds)).help("播放速度").accessibilityLabel("播放速度，现在是 \(Self.speedText(controller.speed)) 倍")
            .modifier(Popup(isOpen: controller.panel == .speeds) { speeds })
            icon(controller.sleep == nil ? "ellipsis" : "moon.zzz.fill", "更多", tint: controller.sleep == nil ? .white : Theme.accent, on: controller.panel == .more) { toggle(.more) }
                .modifier(Popup(isOpen: controller.panel == .more) { SleepMenu(controller: controller) })
            if SmallWindow.isSupported { icon("pip.enter", "小窗播放", size: 16) { controller.enterSmallWindow() }.modifier(Dimmed(!smallWindow.isPossible)) }
            icon("arrow.up.left.and.arrow.down.right", "切换全屏", size: 15) { controller.toggleFullScreen() }
        }
    }

    private var speeds: some View {
        VStack(spacing: 2) {
            ForEach(PlayerController.speeds, id: \.self) { value in
                MenuRow(text: (value == 1 ? "1.0" : Self.speedText(value)) + "x", selected: value == controller.speed, width: 76, alignment: .center) {
                    controller.setSpeed(value)
                    controller.panel = nil
                }
            }
        }
    }

    private func toggle(_ panel: PlayerController.Panel) { controller.panel = controller.panel == panel ? nil : panel }

    private func icon(_ symbol: String, _ label: String, size: CGFloat = 17, frame: CGFloat = 40, tint: Color = .white, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace)).frame(width: frame, height: frame)
        }
        .buttonStyle(PlayerIconStyle(on: on)).help(label).accessibilityLabel(label)
    }
}

/// 播放器里所有按钮共用：悬停时垫一层淡淡的底，按下略微收缩。
struct PlayerIconStyle: ButtonStyle {
    var on = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, on: on) }
    private struct Inner: View {
        let configuration: Configuration
        let on: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false
        var body: some View {
            configuration.label
                .background(.white.opacity(on ? 0.2 : hovering && enabled ? 0.13 : 0), in: Capsule())
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .animation(.spring(duration: 0.25, bounce: 0), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .animation(.easeOut(duration: 0.15), value: on)
                .onHover { hovering = $0 }
                .focusable(false)
        }
    }
}

private struct Dimmed: ViewModifier {
    let off: Bool
    init(_ off: Bool) { self.off = off }
    func body(content: Content) -> some View { content.disabled(off).opacity(off ? 0.32 : 1) }
}

// MARK: 音量

/// 平时只有一个图标，鼠标移上来才展开滑杆，往空着的右边展开，别的按钮不动。
private struct VolumeControl: View {
    let volume: Double
    let toggle: () -> Void
    let set: (Double) -> Void
    @State private var hovering = false
    @State private var dragging = false
    private static let length: CGFloat = 96

    var body: some View {
        let open = hovering || dragging
        HStack(spacing: 2) {
            Button(action: toggle) {
                Group {
                    if volume == 0 { Image(systemName: "speaker.slash.fill") } else { Image(systemName: "speaker.wave.3.fill", variableValue: volume) }
                }
                .font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40)
            }
            .buttonStyle(PlayerIconStyle()).help(volume == 0 ? "取消静音" : "静音").accessibilityLabel(volume == 0 ? "取消静音" : "静音")
            slider.frame(width: open ? Self.length + 20 : 0, alignment: .leading).opacity(open ? 1 : 0).allowsHitTesting(open)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.spring(duration: 0.32, bounce: 0), value: open)
    }

    private var slider: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.28)).frame(height: 5)
            Capsule().fill(.white).frame(width: Self.length * volume, height: 5)
            Circle().fill(.white).shadow(color: .black.opacity(0.4), radius: 3, y: 1).frame(width: 14, height: 14).offset(x: Self.length * volume - 7)
        }
        .frame(width: Self.length, height: 40).padding(.horizontal, 10).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { dragging = true; set(($0.location.x - 10) / Self.length) }
            .onEnded { _ in dragging = false })
        .accessibilityElement().accessibilityLabel("音量").accessibilityValue("\(Int((volume * 100).rounded()))%")
        .accessibilityAdjustableAction { set(volume + ($0 == .increment ? 0.05 : -0.05)) }
    }
}

// MARK: 弹出的列表

/// 浮在按钮上方，也要越过进度条，否则会挡住拖动。
private struct Popup<Card: View>: ViewModifier {
    let isOpen: Bool
    @ViewBuilder let card: () -> Card

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if isOpen {
                card().padding(6)
                    .background(Color(white: 0.1).opacity(0.96), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(.white.opacity(0.08)) }
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                    .fixedSize()
                    .padding(.bottom, 92)
                    .transition(.scale(scale: 0.94, anchor: .bottom).combined(with: .opacity))
            }
        }
    }
}

struct MenuRow: View {
    let text: String
    let selected: Bool
    var width: CGFloat = 150
    var alignment: Alignment = .leading
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 14, weight: selected ? .bold : .medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(selected ? Theme.accent : .white)
                .padding(.horizontal, 10).frame(width: width, height: 32, alignment: alignment)
                .background(.white.opacity(hovering ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct MenuTitle: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5)).padding(.horizontal, 10).frame(height: 26, alignment: .leading) }
}

private struct TrackMenu: View {
    @ObservedObject var tracks: PlayerTracks

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if !tracks.subtitles.isEmpty { column("字幕", [.off] + tracks.subtitles, tracks.subtitle) { tracks.choose(subtitle: $0) } }
            if tracks.audios.count > 1 { column("音轨", tracks.audios, tracks.audio) { tracks.choose(audio: $0) } }
        }
    }

    private func column(_ title: String, _ options: [TrackOption], _ selected: TrackOption?, _ choose: @escaping (TrackOption) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            MenuTitle(text: title)
            let rows = VStack(spacing: 2) { ForEach(options) { o in MenuRow(text: o.title, selected: o == selected, width: 132) { choose(o) } } }
            // 有的片源带几十种语言。
            if options.count > 9 { ScrollView { rows }.frame(height: 9.5 * 34) } else { rows }
        }
    }
}

private struct SleepMenu: View {
    @ObservedObject var controller: PlayerController

    private var choices: [(String, PlayerController.SleepTimer.Mode?)] {
        var end = "播完这部"
        if case .episode = controller.item { end = "播完这集" }
        return [("关", nil)] + [15, 30, 60].map { ("\($0) 分钟", .minutes($0)) } + [(end, .endOfItem)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                MenuTitle(text: "定时停止")
                Spacer(minLength: 0)
                if let deadline = controller.sleep?.deadline {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Text(Format.clock(deadline.timeIntervalSince(t.date).rounded(.up))).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.accent).padding(.trailing, 10)
                    }
                }
            }
            ForEach(choices, id: \.0) { name, mode in
                MenuRow(text: name, selected: controller.sleep?.mode == mode) {
                    controller.setSleep(mode)
                    controller.panel = nil
                }
            }
        }
        .frame(width: 150)
    }
}
