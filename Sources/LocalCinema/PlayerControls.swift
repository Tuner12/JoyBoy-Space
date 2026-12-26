import LocalCinemaCore
import SwiftUI

/// 控制栏的尺寸。整条不超过 76，画面下面的黑边窄时再收紧到 66，尽量碰不到压在画面下沿的字幕。
struct PlayerMetrics {
    let isWide: Bool
    private let isRoomy: Bool

    init(size: CGSize) {
        isWide = size.width >= 1100
        let picture = min(size.height, size.width * 9 / 16)
        // 压在画面里的字幕，字的下沿大约在画面高度的 95.6% 处。
        isRoomy = isWide && (size.height - picture) / 2 + picture * 0.044 > 76
    }

    var margin: CGFloat { isWide ? Theme.margin : 36 }
    var bottom: CGFloat { isRoomy ? 12 : 8 }
    var buttons: CGFloat { isRoomy ? 36 : 34 }
    var gap: CGFloat { isRoomy ? 4 : 2 }
    var timeline: CGFloat { isRoomy ? 24 : 22 }
    var height: CGFloat { bottom + buttons + gap + timeline }
    /// 时间线单独出现时，下面留这么多。
    static let lowTimeline: CGFloat = 14
    /// 列表、卡片和字幕让到这么高。
    static let clearance: CGFloat = 88
}

/// 盖在画面上的控件：上面片名，下面进度条和一排按钮。
struct PlayerControls: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var controller: PlayerController
    @ObservedObject var smallWindow: SmallWindow
    @ObservedObject var tracks: PlayerTracks
    let chrome: PlayerChrome

    /// 2、1.5、0.75：整数不带小数点。
    static func speedText(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }

    var body: some View {
        GeometryReader { g in
            let m = PlayerMetrics(size: g.size)
            ZStack {
                if chrome == .full { top(m).frame(maxHeight: .infinity, alignment: .top).transition(.opacity) }
                if chrome != .hidden { bottom(m).frame(maxHeight: .infinity, alignment: .bottom).transition(.opacity) }
            }
            .overlayPreferenceValue(PanelButtons.self) { buttons in
                GeometryReader { g in
                    if chrome == .full, let panel = controller.panel, let button = buttons[panel] {
                        let width = panelWidth(panel)
                        // 正对着按钮，靠右时贴着边距。
                        PanelCard { card(panel, isWide: m.isWide) }.frame(width: width)
                            .padding(.trailing, max(m.margin, g.size.width - g[button].midX - width / 2)).padding(.bottom, PlayerMetrics.clearance)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .transition(.scale(scale: 0.96, anchor: UnitPoint(x: g[button].midX / max(1, g.size.width), y: 1)).combined(with: .opacity))
                    }
                }
                .animation(.spring(duration: 0.26, bounce: 0), value: controller.panel)
            }
        }
    }

    // MARK: 上面

    private func top(_ m: PlayerMetrics) -> some View {
        HStack(alignment: .top, spacing: 4) {
            icon("chevron.left", "退出播放", size: 18, height: 36) { controller.exit() }
            VStack(alignment: .leading, spacing: 3) {
                Text(controller.item.title).font(.system(size: 18, weight: .bold))
                if let sub = controller.item.subtitle { Text(sub).font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)) }
            }
            .lineLimit(1).padding(.top, 6)
            Spacer(minLength: 0)
        }
        .modifier(OnPicture())
        .onHover { controller.pointerOverControls = $0 }
        .padding(.leading, m.margin - 12).padding(.trailing, m.margin)
        // 窗口里要躲开左上角的三个按钮。
        .padding(.top, controller.isFullScreen ? 24 : 44)
    }

    // MARK: 下面

    private func bottom(_ m: PlayerMetrics) -> some View {
        let low = controller.timelineIsLow
        return ZStack(alignment: .bottom) {
            if chrome == .full { buttons(m).padding(.bottom, m.bottom).transition(.opacity) }
            timeline(m).padding(.bottom, low ? PlayerMetrics.lowTimeline : m.bottom + m.buttons + m.gap)
        }
        .padding(.horizontal, m.margin)
        .frame(height: low ? PlayerMetrics.lowTimeline + m.timeline : m.height, alignment: .bottom)
        // 点在按钮之间的空隙里，不要变成点画面暂停。
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { controller.panel = nil } }
        .onHover { controller.pointerOverControls = $0 }
    }

    private func timeline(_ m: PlayerMetrics) -> some View {
        HStack(spacing: 12) {
            clock(Format.clock(controller.position)).frame(width: 64, alignment: .leading)
                .overlay(alignment: .leading) {
                    // 按钮不在时，靠它看出是停着的。挂在边距里，时间不用让位。
                    if chrome == .timeline, !controller.isPlaying, !controller.isLoading { Image(systemName: "pause.fill").font(.system(size: 10, weight: .bold)).offset(x: -17).modifier(OnPicture()).transition(.opacity) }
                }
            Scrubber(controller: controller, height: m.timeline)
            Button { model.settings.showsEndTime.toggle() } label: {
                Group {
                    if model.settings.showsEndTime {
                        TimelineView(.periodic(from: .now, by: 5)) { t in clock(endTime(from: t.date)) }
                    } else { clock("−" + Format.clock(controller.duration - controller.position)) }
                }
                .frame(width: 64, height: m.timeline, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false).accessibilityLabel(model.settings.showsEndTime ? "结束时刻" : "剩余时间")
        }
        .frame(height: m.timeline)
    }

    private func clock(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.9)).fixedSize().modifier(OnPicture())
    }

    private func endTime(from now: Date) -> String {
        let end = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(max(0, controller.duration - controller.position) / controller.speed))
        return String(format: "%d:%02d 结束", end.hour ?? 0, end.minute ?? 0)
    }

    private func buttons(_ m: PlayerMetrics) -> some View {
        ZStack {
            VolumeControl(volume: controller.volume, length: m.isWide ? 96 : 72, height: m.buttons, toggle: { controller.toggleMute() }, set: { controller.setVolume($0, shows: false) })
                .padding(.leading, -7).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 20) {
                icon("gobackward.10", "快退 10 秒", size: 20, height: m.buttons) { controller.skip(-10) }
                icon(controller.isPlaying ? "pause.fill" : "play.fill", controller.isPlaying ? "暂停" : "播放", size: 26, width: 48, height: m.buttons) { controller.togglePlay(from: "按钮") }
                icon("goforward.10", "快进 10 秒", size: 20, height: m.buttons) { controller.skip(10) }
            }
            tools(m).padding(.trailing, -10).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: m.buttons)
        .modifier(OnPicture())
    }

    private func tools(_ m: PlayerMetrics) -> some View {
        HStack(spacing: 14) {
            if let sleep = controller.sleep {
                Button { toggle(.more) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "moon.fill").font(.system(size: 13, weight: .semibold))
                        if let deadline = sleep.deadline {
                            TimelineView(.periodic(from: .now, by: 1)) { t in Text("\(max(1, Int((deadline.timeIntervalSince(t.date) / 60).rounded(.up))))").font(.system(size: 13, weight: .semibold)).monospacedDigit() }
                        }
                    }
                    .foregroundStyle(Theme.accent).padding(.horizontal, 8).frame(height: m.buttons)
                }
                .buttonStyle(PlayerIconStyle()).accessibilityLabel("定时停止")
            }
            // 电影没有这两个；剧集总是显示，最后一集时“下一集”变灰。
            if case .episode = controller.item {
                HStack(spacing: 6) {
                    icon("forward.end.fill", "下一集", height: m.buttons) { controller.playNext() }.modifier(Dimmed(controller.item.next == nil))
                    icon("list.bullet", "选集", height: m.buttons) { toggle(.episodes) }
                }
            }
            HStack(spacing: 6) {
                Button { toggle(.speeds) } label: {
                    Text(controller.speed == 1 ? "倍速" : Self.speedText(controller.speed) + "x")
                        .font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(controller.speed == 1 ? .white : Theme.accent)
                        .frame(width: 44, height: m.buttons)
                }
                .buttonStyle(PlayerIconStyle(on: controller.panel == .speeds)).help("播放速度").accessibilityLabel("播放速度，现在是 \(Self.speedText(controller.speed)) 倍")
                .modifier(PanelButton(.speeds))
                if !tracks.isEmpty {
                    icon("captions.bubble.fill", "字幕和音轨", height: m.buttons, on: controller.panel == .tracks) { toggle(.tracks) }.modifier(PanelButton(.tracks))
                }
            }
            HStack(spacing: 6) {
                if m.isWide, SmallWindow.isSupported { icon("pip.enter", "小窗播放", height: m.buttons) { controller.enterSmallWindow() }.modifier(Dimmed(!smallWindow.isPossible)) }
                icon("ellipsis", "更多", height: m.buttons, on: controller.panel == .more) { toggle(.more) }.modifier(PanelButton(.more))
                icon(controller.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", controller.isFullScreen ? "退出全屏" : "进入全屏", size: 15, height: m.buttons) { controller.toggleFullScreen() }
            }
        }
    }

    private func toggle(_ panel: PlayerController.Panel) { controller.panel = controller.panel == panel ? nil : panel }

    private func icon(_ symbol: String, _ label: String, size: CGFloat = 16, width: CGFloat = 36, height: CGFloat, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace)).frame(width: width, height: height)
        }
        .buttonStyle(PlayerIconStyle(on: on)).help(label).accessibilityLabel(label)
    }

    // MARK: 弹出的列表

    private func panelWidth(_ panel: PlayerController.Panel) -> CGFloat {
        switch panel {
        case .speeds: return 88
        case .tracks: return !tracks.subtitles.isEmpty && tracks.audios.count > 1 ? 282 : 146
        case .more: return 216
        case .episodes: return 0
        }
    }

    @ViewBuilder private func card(_ panel: PlayerController.Panel, isWide: Bool) -> some View {
        switch panel {
        case .speeds:
            VStack(spacing: 2) {
                ForEach(PlayerController.speeds, id: \.self) { value in
                    MenuRow(text: (value == 1 ? "1.0" : Self.speedText(value)) + "x", selected: value == controller.speed, alignment: .center) {
                        controller.setSpeed(value)
                        controller.panel = nil
                    }
                }
            }
        case .tracks: TrackMenu(tracks: tracks)
        case .more: MoreMenu(controller: controller, smallWindow: smallWindow, isWide: isWide)
        case .episodes: EmptyView()
        }
    }
}

/// 亮的画面上也看得清。
private struct OnPicture: ViewModifier {
    func body(content: Content) -> some View { content.shadow(color: .black.opacity(0.35), radius: 3) }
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
    let length: CGFloat
    let height: CGFloat
    let toggle: () -> Void
    let set: (Double) -> Void
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        let open = hovering || dragging
        HStack(spacing: 2) {
            Button(action: toggle) {
                Group {
                    if volume == 0 { Image(systemName: "speaker.slash.fill") } else { Image(systemName: "speaker.wave.3.fill", variableValue: volume) }
                }
                .font(.system(size: 16, weight: .semibold)).frame(width: 22, alignment: .leading).frame(width: 36, height: height)
            }
            .buttonStyle(PlayerIconStyle()).help(volume == 0 ? "取消静音" : "静音").accessibilityLabel(volume == 0 ? "取消静音" : "静音")
            slider.frame(width: open ? length + 20 : 0, alignment: .leading).opacity(open ? 1 : 0).allowsHitTesting(open)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.spring(duration: 0.32, bounce: 0), value: open)
    }

    private var slider: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.28)).frame(height: 4)
            Capsule().fill(.white).frame(width: length * volume, height: 4)
            Circle().fill(.white).shadow(color: .black.opacity(0.4), radius: 3, y: 1).frame(width: 12, height: 12).offset(x: length * volume - 6)
        }
        .frame(width: length, height: height).padding(.horizontal, 10).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { dragging = true; set(($0.location.x - 10) / length) }
            .onEnded { _ in dragging = false })
        .accessibilityElement().accessibilityLabel("音量").accessibilityValue("\(Int((volume * 100).rounded()))%")
        .accessibilityAdjustableAction { set(volume + ($0 == .increment ? 0.05 : -0.05)) }
    }
}

// MARK: 弹出的列表

/// 每个按钮在哪里，列表好正对着它弹出来。
private struct PanelButtons: PreferenceKey {
    static let defaultValue: [PlayerController.Panel: Anchor<CGRect>] = [:]
    static func reduce(value: inout [PlayerController.Panel: Anchor<CGRect>], nextValue: () -> [PlayerController.Panel: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

private struct PanelButton: ViewModifier {
    let panel: PlayerController.Panel
    init(_ panel: PlayerController.Panel) { self.panel = panel }
    func body(content: Content) -> some View { content.anchorPreference(key: PanelButtons.self, value: .bounds) { [panel: $0] } }
}

private struct PanelCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        content().padding(6)
            .background(Color(white: 0.1).opacity(0.96), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(.white.opacity(0.08)) }
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            // 点在空隙里不要变成点画面。
            .contentShape(Rectangle()).onTapGesture {}
    }
}

struct MenuRow: View {
    var symbol: String?
    let text: String
    let selected: Bool
    var alignment: Alignment = .leading
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 20) }
                Text(text).font(.system(size: 14, weight: selected ? .bold : .medium)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(selected ? Theme.accent : .white)
            .padding(.horizontal, 10).frame(height: 32).frame(maxWidth: .infinity, alignment: alignment)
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
            let rows = VStack(spacing: 2) { ForEach(options) { o in MenuRow(text: o.title, selected: o == selected) { choose(o) } } }
            // 有的片源带几十种语言。
            if options.count > 9 { ScrollView { rows }.frame(height: 9.5 * 34) } else { rows }
        }
    }
}

private struct MoreMenu: View {
    @ObservedObject var controller: PlayerController
    @ObservedObject var smallWindow: SmallWindow
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !isWide, SmallWindow.isSupported {
                row("pip.enter", "小窗播放") { controller.enterSmallWindow() }.modifier(Dimmed(!smallWindow.isPossible))
            }
            row("rectangle.arrowtriangle.2.outward", "铺满", on: controller.fills) { controller.setFill(!controller.fills) }
            row("waveform.and.person.filled", "对白增强", on: controller.boostsDialogue && controller.canBoostDialogue) { controller.toggleDialogue() }.modifier(Dimmed(!controller.canBoostDialogue))
            row("waveform.badge.minus", "降低响声", on: controller.evensLoudness) { controller.toggleEvened() }
            row("camera.fill", "截图") {
                controller.takeFrame()
                controller.panel = nil
            }
            SleepRow(controller: controller)
        }
    }

    private func row(_ symbol: String, _ text: String, on: Bool = false, _ action: @escaping () -> Void) -> some View { MenuRow(symbol: symbol, text: text, selected: on, action: action) }
}

/// 点一下定时，再点一下取消。
private struct SleepRow: View {
    @ObservedObject var controller: PlayerController

    private var choices: [(String, PlayerController.SleepTimer.Mode)] {
        var end = "本片"
        if case .episode = controller.item { end = "本集" }
        return [15, 30, 60].map { ("\($0) 分", .minutes($0)) } + [(end, .endOfItem)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "moon.fill").font(.system(size: 13, weight: .semibold)).frame(width: 20)
                Text("定时停止").font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
                if let deadline = controller.sleep?.deadline {
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        Text(Format.clock(deadline.timeIntervalSince(t.date).rounded(.up))).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            HStack(spacing: 4) {
                ForEach(choices, id: \.0) { name, mode in
                    let on = controller.sleep?.mode == mode
                    Button { controller.setSleep(on ? nil : mode) } label: {
                        Text(name).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(on ? Color(white: 0.08) : .white)
                            .frame(maxWidth: .infinity).frame(height: 28)
                            .background(on ? .white : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable(false).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
        }
    }
}
