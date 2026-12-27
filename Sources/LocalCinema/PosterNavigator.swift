import AppKit
import Combine
import LocalCinemaCore
import SwiftUI

/// 卡片在哪一层页面里。首页一直留在后面，搜索时海报墙也留着，要分清哪些卡片是现在看得见的。
enum PosterScope: Hashable {
    case home, page, search, detail(Int)
    var isBrowsing: Bool { if case .detail = self { return false } else { return true } }
}

/// 一张卡片的登记信息。选中和起飞只改这里，别的卡片不用重画。
@MainActor @Observable final class CardAnchor {
    /// 被方向键选中时有值，每次选中都是新的号。
    fileprivate var pick: Int?
    var isSelected: Bool { pick != nil }
    /// 在鼠标下面。
    fileprivate(set) var isHovered = false
    /// 图正在转场里飞，原位置先空着。
    var isLifted = false

    @ObservationIgnored var itemID = ""
    @ObservationIgnored var scope = PosterScope.page
    @ObservationIgnored var proxy: GeometryProxy?
    @ObservationIgnored fileprivate var restingProxy: GeometryProxy?
    /// 在哪一排的放大镜下面。
    @ObservationIgnored fileprivate weak var lens: PosterLens?
    @ObservationIgnored var image: CGImage?
    /// 回车时做什么。
    @ObservationIgnored var open: () -> Void = {}
    /// 鼠标停上去或方向键选中时做什么。
    @ObservationIgnored var focus: () -> Void = {}

    /// 图片现在画在窗口里的位置，放大了的按放大的算，左上角为原点。用到时才算，滑动时没有开销。
    var frame: CGRect? { proxy.map { $0.frame(in: .global) }.flatMap { $0.width > 1 ? $0 : nil } }
    /// 没有放大时的位置。方向键按这个找下一张。
    fileprivate var resting: CGRect? { restingProxy.map { $0.frame(in: .global) }.flatMap { $0.width > 1 ? $0 : nil } }
}

/// 方向键选海报。卡片自己登记，按屏幕上的位置决定下一张是谁，所以任何排法的页面都能用。
@MainActor @Observable final class PosterNavigator {
    static let shared = PosterNavigator()

    /// 正在用键盘；鼠标一动就变回 false。
    private(set) var usingKeys = false

    enum Move { case left, right, up, down }

    @ObservationIgnored private var cards: [ObjectIdentifier: CardAnchor] = [:]
    @ObservationIgnored private weak var selected: CardAnchor?
    @ObservationIgnored private var picks = 0
    @ObservationIgnored private var lost: (id: String, scope: PosterScope)?
    @ObservationIgnored private weak var hovered: CardAnchor? {
        didSet {
            guard oldValue !== hovered else { return }
            oldValue?.isHovered = false
            hovered?.isHovered = true
        }
    }
    /// 用鼠标打开的那张，返回后按方向键从它开始。
    @ObservationIgnored weak var lastOpened: CardAnchor?
    @ObservationIgnored private weak var pageScroll: NSScrollView?
    @ObservationIgnored private var sight: (() -> (CardAnchor, NSView, CGFloat?)?)?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var typing: AnyCancellable?
    @ObservationIgnored private var mouseAt = NSPoint.zero
    /// 上下换排时尽量保持在同一列。
    @ObservationIgnored private var column: CGFloat?
    @ObservationIgnored private var lastMove = Move.right
    /// 按得快时，下一排可能还没排出来，等它一出现就接着走。
    @ObservationIgnored private var pending: (move: Move, until: Date)?

    // MARK: 登记

    func add(_ card: CardAnchor) {
        cards[ObjectIdentifier(card)] = card
        // 滚动时格子可能被收走又重建，选中的还是同一部。
        if usingKeys, selected.map({ cards[ObjectIdentifier($0)] == nil }) ?? true, let lost, lost.id == card.itemID, lost.scope == card.scope { select(card) }
        if pending != nil { DispatchQueue.main.async { self.resume() } }
    }

    func remove(_ card: CardAnchor) {
        cards[ObjectIdentifier(card)] = nil
        if hovered === card { hovered = nil }
    }

    func hover(_ card: CardAnchor, _ inside: Bool) {
        guard card.lens == nil || Motion.isReduced else { return }
        if inside {
            hovered = card
            if !usingKeys { card.focus() }
        } else if hovered === card { hovered = nil }
    }

    /// 横排由放大镜来说鼠标下面是谁：鼠标在缝里时算最近的那张，手指拨动时鼠标没动也会换。`x` 是没有放大时的窗口横坐标。
    func sweep(_ lens: PosterLens, at x: CGFloat) {
        guard !usingKeys else { return }
        var nearest: (card: CardAnchor, away: CGFloat)?
        for card in active where card.lens === lens {
            guard let f = card.resting else { continue }
            let away = max(0, f.minX - x, x - f.maxX)
            if away < nearest?.away ?? 24 { nearest = (card, away) }
        }
        guard nearest?.card !== hovered else { return }
        hovered = nearest?.card
        nearest?.card.focus()
    }

    func leave(_ lens: PosterLens) {
        if hovered?.lens === lens { hovered = nil }
    }

    /// 某部片在某一页里看得见的那张卡片。
    func visibleCard(_ id: String, in scope: PosterScope) -> CardAnchor? {
        cards.values.first { $0.itemID == id && $0.scope == scope && isVisible($0) }
    }

    func isVisible(_ card: CardAnchor, least: CGFloat = 0.5) -> Bool {
        guard cards[ObjectIdentifier(card)] != nil, let f = card.resting, let size = window?.contentView?.bounds.size else { return false }
        let seen = f.intersection(CGRect(x: 0, y: 48, width: size.width, height: size.height - 48))
        return !seen.isNull && seen.width * seen.height >= f.width * f.height * least
    }

    // MARK: 按键

    func start(_ model: AppModel, window: NSWindow) {
        self.model = model
        self.window = window
        guard monitor == nil else { return }
        // 搜索的字一变，选中的就不算数了。
        typing = model.typed.$text.dropFirst().removeDuplicates().sink { [weak self] _ in self?.clear() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .mouseMoved, .leftMouseDown, .scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
        }
    }

    func clear() {
        select(nil)
        usingKeys = false
        pending = nil
        column = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else {
            var isTaken = false
            if event.type == .scrollWheel {
                // 松手后的惯性不算在用鼠标，也不能和方向键抢；手真的又滑了才让开。
                if event.momentumPhase != [], usingKeys { return true }
                if event.momentumPhase == [] { ScrollGlide.shared.stop() }
                isTaken = HeroSwipe.shared.take(event, isHome: model?.scope == .home && model?.player == nil && window?.attachedSheet == nil)
            }
            guard usingKeys else { return isTaken }
            if event.type == .mouseMoved, hypot(event.locationInWindow.x - mouseAt.x, event.locationInWindow.y - mouseAt.y) < 2 { return false }
            clear()
            hovered?.focus()
            return isTaken
        }
        guard let model, let window, event.window === window, window.attachedSheet == nil, model.player == nil,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        let editor = window.firstResponder as? NSTextView
        if editor == nil, turnPage(event.keyCode) { return true }
        guard model.path.isEmpty else { return false }
        if let editor {
            // 打字时只接管“下”：从搜索框走到结果里。输入法在选字时什么都不碰。
            // 框里是空的时，有最近搜索，方向键就归它；没有才用来选片。
            let isOurs = model.query.isEmpty ? (123...126).contains(event.keyCode) && BrowseStore.shared.memory.searches.isEmpty : event.keyCode == 125
            guard isOurs, !editor.hasMarkedText(), firstVisible() != nil else { return false }
            window.makeFirstResponder(nil)
        }
        switch event.keyCode {
        case 123: move(.left)
        case 124: move(.right)
        case 125: editor == nil || model.query.isEmpty ? move(.down) : begin(at: firstVisible())
        case 126: move(.up)
        case 36, 76:
            guard usingKeys, let selected, isVisible(selected, least: 0.1) else { return false }
            if !event.isARepeat { selected.open() }
        case 53:
            if !model.query.isEmpty { model.query = "" } else if usingKeys { clear() } else { return false }
        default: return false
        }
        return true
    }

    /// Home、End 到头到尾，Page Up、Page Down 翻一屏。
    private func turnPage(_ key: UInt16) -> Bool {
        guard [115, 116, 119, 121].contains(key), let content = window?.contentView else { return false }
        let middle = content.convert(NSPoint(x: content.bounds.midX, y: content.bounds.midY), to: content.superview)
        var view = content.hitTest(middle)
        while let v = view {
            if let scroll = v as? NSScrollView, let doc = scroll.documentView, doc.frame.height > scroll.contentView.bounds.height + 1 {
                clear()
                let clip = scroll.contentView.bounds, at = ScrollGlide.shared.target(of: scroll)?.y ?? clip.minY, page = clip.height - 200
                switch key {
                case 115: ScrollGlide.shared.leap(scroll, y: 0)
                case 119: ScrollGlide.shared.leap(scroll, y: doc.frame.height - clip.height)
                default: ScrollGlide.shared.move(scroll, y: key == 116 ? at - page : at + page, duration: 0.5)
                }
                return true
            }
            view = v.superview
        }
        return false
    }

    // MARK: 移动

    private var active: [CardAnchor] {
        guard let model else { return [] }
        return cards.values.filter { $0.scope == model.scope }
    }

    private func firstVisible() -> CardAnchor? {
        active.filter { isVisible($0) }.min { a, b in
            guard let a = a.resting, let b = b.resting else { return false }
            return abs(a.minY - b.minY) > 40 ? a.minY < b.minY : a.minX < b.minX
        }
    }

    private func move(_ move: Move) {
        guard let model else { return }
        // 正在滚过去的那张可能还没露出来，照样从它接着走。
        let from = usingKeys && selected?.scope == model.scope && selected?.resting != nil ? selected
            : [hovered, lastOpened].compactMap { $0 }.first { $0.scope == model.scope && isVisible($0) }
        guard let from else { return begin(at: firstVisible()) }
        lastMove = move
        if let next = neighbor(of: from, move) {
            pending = nil
            begin(at: next)
        } else if move == .up {
            begin(at: from)
            // 已经是第一排：搜索时回到搜索框，其他页面滚回顶上。
            if !model.query.isEmpty {
                clear()
                model.searchRequests += 1
            }
            else if model.scope == .page, let pageScroll { ScrollGlide.shared.leap(pageScroll, y: 0) }
        } else {
            begin(at: from)
            pending = (move, Date().addingTimeInterval(0.35))
        }
    }

    private func resume() {
        guard let (move, until) = pending else { return }
        guard until > Date(), let selected, let next = neighbor(of: selected, move) else {
            if until <= Date() { pending = nil }
            return
        }
        pending = nil
        lastMove = move
        begin(at: next)
    }

    private func neighbor(of card: CardAnchor, _ move: Move) -> CardAnchor? {
        guard let here = card.resting, let width = window?.contentView?.bounds.width else { return nil }
        // 同一排的上沿差不多齐。
        let others = active.compactMap { c in c === card ? nil : c.resting.map { (card: c, frame: $0) } }
        switch move {
        case .left, .right:
            column = nil
            let row = others.filter { abs($0.frame.minY - here.minY) < 40 && (move == .right ? $0.frame.midX > here.midX + 1 : $0.frame.midX < here.midX - 1) }
            return row.min { abs($0.frame.midX - here.midX) < abs($1.frame.midX - here.midX) }?.card
        case .up, .down:
            let x = column ?? here.midX
            column = x
            let beyond = others.filter { (move == .down ? $0.frame.minY > here.minY + 40 : $0.frame.minY < here.minY - 40) && $0.frame.minX > -1 && $0.frame.maxX < width + 1 }
            guard let nearest = beyond.map({ abs($0.frame.minY - here.minY) }).min() else { return nil }
            return beyond.filter { abs($0.frame.minY - here.minY) < nearest + 40 }.min { abs($0.frame.midX - x) < abs($1.frame.midX - x) }?.card
        }
    }

    private func begin(at card: CardAnchor?) {
        guard let card else { return }
        if !usingKeys {
            usingKeys = true
            mouseAt = window?.mouseLocationOutsideOfEventStream ?? .zero
            window?.acceptsMouseMovedEvents = true
            if NSApp.isActive { NSCursor.setHiddenUntilMouseMoves(true) }
        }
        select(card)
        card.focus()
    }

    private func select(_ card: CardAnchor?) {
        guard selected !== card else { return }
        picks += 1
        selected?.pick = nil
        selected = card
        card?.pick = picks
        lost = card.map { ($0.itemID, $0.scope) }
    }

    // MARK: 滚到看得见的地方

    /// `probe` 只放在选中的那张卡片里，用它找到外面的横排和整页。
    fileprivate func reveal(_ card: CardAnchor, from probe: NSView, pitch: CGFloat?) {
        guard card === selected else { return }
        sight = { [weak card, weak probe] in card.flatMap { c in probe.map { (c, $0, pitch) } } }
        follow()
    }

    /// 滚动的每一帧都重新瞄准：懒加载的排一出现，后面的内容会整体挪位置。
    fileprivate func follow() {
        guard let (card, probe, pitch) = sight?(), card === selected, probe.window != nil else { return }
        var view = probe.superview
        while let v = view {
            if let scroll = v as? NSScrollView, let doc = scroll.documentView {
                let clip = scroll.contentView.bounds, r = doc.convert(probe.bounds, from: probe)
                if doc.frame.width > clip.width + 1 { slide(scroll, to: r, clip: clip, pitch: pitch) }
                else {
                    pageScroll = scroll
                    // 海报下面还有两行字；一页页的海报墙再多露一点，下一排才会提前排好。
                    let home = card.scope == .home
                    var low = r.maxY + (home ? 50 : 150) - clip.height
                    let high = r.minY - (home ? 106 : 148)
                    // 第一排贴着窗口底边正好放得下，往下的排多留一点空。
                    if home { low = low > 8 ? low + 22 : 0 }
                    // 正在滚的按终点算，不会来回拉扯。首页上下换排时，选中的那排总停在窗口底部，上面留给大图。
                    let at = ScrollGlide.shared.target(of: scroll)?.y ?? clip.minY
                    if home, lastMove == .up || lastMove == .down { ScrollGlide.shared.move(scroll, y: low) }
                    else if at < low { ScrollGlide.shared.move(scroll, y: low) }
                    else if at > high { ScrollGlide.shared.move(scroll, y: high) }
                }
            }
            view = v.superview
        }
    }

    /// 横排按整张移动，左右各多露一张。
    private func slide(_ scroll: NSScrollView, to r: CGRect, clip: CGRect, pitch: CGFloat?) {
        let pitch = pitch ?? r.width + 20, start = r.minX - Theme.margin
        let fits = max(1, ((clip.width - Theme.margin * 2 + pitch - r.width) / pitch).rounded(.down))
        let now = ((start - (ScrollGlide.shared.target(of: scroll)?.x ?? clip.minX)) / pitch)
        let slot = min(max(now.rounded(), fits > 2 ? 1 : 0), max(0, fits - 2))
        if abs(slot - now) > 0.02 { ScrollGlide.shared.move(scroll, x: start - slot * pitch) }
    }
}

extension AppModel {
    /// 现在看得见的是哪一层。
    var scope: PosterScope {
        if !path.isEmpty { return .detail(path.count) }
        return !typed.isBlank ? .search : tab == .home ? .home : .page
    }
}

/// 只在选中的卡片里出现一下，告诉导航它外面是哪几个滚动区。
private struct RevealProbe: NSViewRepresentable {
    let card: CardAnchor
    let pitch: CGFloat?

    final class Probe: NSView {
        var found: ((NSView) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            guard window != nil else { return }
            // 等这一轮排版完，位置才是对的。
            // 刚重建的格子位置可能还会变，过一会儿再核对一次。
            for delay in [0, 0.15, 0.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in if let self, self.window != nil { self.found?(self) } }
            }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.found = { [card, pitch] in PosterNavigator.shared.reveal(card, from: $0, pitch: pitch) }
        return view
    }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// 横排自己的滚动区，箭头翻页时用。
@MainActor final class ScrollHandle {
    fileprivate weak var probe: NSView?
    var scroll: NSScrollView? { probe?.enclosingScrollView }

    /// 鼠标在不在这一排里，在的话是哪儿。
    var pointer: CGFloat? {
        guard let scroll, let window = scroll.window else { return nil }
        let at = scroll.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return scroll.bounds.contains(at) ? at.x : nil
    }

    /// 从头算起滚到多远。
    func slide(to offset: CGFloat) {
        guard let probe, let scroll, let doc = scroll.documentView else { return }
        ScrollGlide.shared.move(scroll, x: doc.convert(probe.bounds, from: probe).minX - Theme.margin + offset, duration: 0.6)
    }
}

/// 放在横排内容的背后，长宽和内容一样。
struct ScrollFinder: NSViewRepresentable {
    let handle: ScrollHandle
    private final class Probe: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        handle.probe = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

// MARK: 卡片用的修饰

extension EnvironmentValues {
    @Entry var cardAnchor: CardAnchor?
    @Entry var posterScope = PosterScope.page
    /// 横排里一张卡片加间距的宽度。
    @Entry var railPitch: CGFloat?
}

/// 加在卡片的图片上：记下位置，选中时滚过去，转场时先藏起来。
/// 图画在一个空位上面，放大时只重画图，外面的排版不用重算；所以大小要在这之后再定。
struct CardPicture: ViewModifier {
    let anchor: CardAnchor
    @Environment(\.railPitch) private var pitch
    @Environment(\.posterLens) private var lens

    func body(content: Content) -> some View {
        let _ = anchor.lens = lens
        Color.clear
            .overlay {
                content
                    .opacity(anchor.isLifted ? 0 : 1)
                    // 图飞走时原位置照样能点。
                    .contentShape(Rectangle())
                    .background { GeometryReader { proxy in note { anchor.proxy = proxy } } }
                    .modifier(LensPicture())
            }
            .background { GeometryReader { proxy in note { anchor.restingProxy = proxy } } }
            // 很快地离开又回来时，也要换一个新的，不然不会再报到。
            .background { if let pick = anchor.pick { RevealProbe(card: anchor, pitch: pitch).id(pick).transition(.identity).allowsHitTesting(false) } }
            .background { if let lens, anchor.isSelected { LensPick(lens: lens, card: anchor) } }
    }

    private func note(_ write: () -> Void) -> some View {
        write()
        return Color.clear.allowsHitTesting(false)
    }
}

/// 加在整张卡片上：登记给方向键用，`focus` 在停上去或选中时调用。
struct SelectableCard: ViewModifier {
    let anchor: CardAnchor
    let id: String
    let open: () -> Void
    var focus: () -> Void = {}
    @Environment(\.posterScope) private var scope

    func body(content: Content) -> some View {
        let _ = update()
        content
            .environment(\.cardAnchor, anchor)
            .onHover { PosterNavigator.shared.hover(anchor, $0) }
            .onAppear { PosterNavigator.shared.add(anchor) }
            .onDisappear { PosterNavigator.shared.remove(anchor) }
    }

    private func update() {
        anchor.itemID = id
        anchor.scope = scope
        anchor.open = open
        anchor.focus = focus
    }
}

// MARK: 平滑滚动

/// 临界阻尼的弹簧滚动。按住方向键时只是不断换目标，速度是连着的，不会一顿一顿。
@MainActor final class ScrollGlide: NSObject {
    static let shared = ScrollGlide()

    private struct Track {
        weak var scroll: NSScrollView?
        var target: CGPoint
        var velocity = CGVector.zero
        var omega: CGFloat = 0
    }
    private var tracks: [ObjectIdentifier: Track] = [:]
    private var link: CADisplayLink?
    func target(of scroll: NSScrollView) -> CGPoint? { tracks[ObjectIdentifier(scroll)]?.target }

    func move(_ scroll: NSScrollView, x: CGFloat? = nil, y: CGFloat? = nil, duration: CGFloat = 0.38) {
        let clip = scroll.contentView, id = ObjectIdentifier(scroll)
        var track = tracks[id] ?? Track(scroll: scroll, target: clip.bounds.origin)
        let wanted = CGPoint(x: x ?? track.target.x, y: max(-10_000, y ?? track.target.y))
        track.target = clip.constrainBoundsRect(CGRect(origin: wanted, size: clip.bounds.size)).origin
        track.omega = 2 * .pi / duration
        if Motion.isReduced {
            tracks[id] = nil
            return place(scroll, track.target)
        }
        tracks[id] = track
        if link == nil {
            link = (scroll.window?.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(step))
            link?.add(to: .main, forMode: .common)
        }
    }

    /// 去很远的地方：先跳到差一屏，再滑过去。中间几百张海报不用一张张经过。
    func leap(_ scroll: NSScrollView, y: CGFloat) {
        let clip = scroll.contentView.bounds, gap = y - clip.minY
        if abs(gap) > clip.height * 2 {
            tracks[ObjectIdentifier(scroll)] = nil
            place(scroll, CGPoint(x: clip.minX, y: y - (gap > 0 ? clip.height : -clip.height)))
        }
        move(scroll, y: y, duration: 0.5)
    }

    func stop() {
        tracks = [:]
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let dt = min(1 / 30, max(1 / 240, link.targetTimestamp - link.timestamp))
        func advance(_ x: CGFloat, _ v: inout CGFloat, to target: CGFloat, _ omega: CGFloat) -> CGFloat {
            let d = x - target, c = v + omega * d, decay = exp(-omega * dt)
            v = (v - omega * c * dt) * decay
            return target + (d + c * dt) * decay
        }
        PosterNavigator.shared.follow()
        for (id, var track) in tracks {
            guard let scroll = track.scroll, scroll.window != nil else { tracks[id] = nil; continue }
            let now = scroll.contentView.bounds.origin
            var next = CGPoint(x: advance(now.x, &track.velocity.dx, to: track.target.x, track.omega), y: advance(now.y, &track.velocity.dy, to: track.target.y, track.omega))
            let done = hypot(next.x - track.target.x, next.y - track.target.y) < 0.4 && hypot(track.velocity.dx, track.velocity.dy) < 8
            if done { next = track.target }
            place(scroll, next)
            tracks[id] = done ? nil : track
        }
        if tracks.isEmpty { stop() }
    }

    private func place(_ scroll: NSScrollView, _ origin: CGPoint) {
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

enum Motion {
    /// 系统设置里的“减弱动态效果”。
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
