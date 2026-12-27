import AppKit
import LocalCinemaCore
import SwiftUI

/// 一排海报的放大镜，像程序坞。鼠标指到哪儿、方向键选到哪张，哪儿就鼓起来；手指拨动时它留在鼠标下面，海报从中间流过去。
@MainActor @Observable final class PosterLens: NSObject {
    /// 整排内容和整排外框的坐标系。滚动区自己的坐标从页边距以内算起，和鼠标的对不上，所以都用外框的。
    nonisolated static let row = "lens.row", rail = "lens.rail"

    private(set) var wave: DockWave
    /// 看得见的宽度。
    var width: CGFloat = 0

    /// 鼠标的横向位置。
    @ObservationIgnored private var pointer: CGFloat?
    /// 方向键选中的那张在整排里的中线。
    @ObservationIgnored private var picked: (card: ObjectIdentifier, middle: CGFloat)?
    /// 整排内容现在的两端，滑动时一直在变。
    @ObservationIgnored private var row: ClosedRange<CGFloat> = 0...0
    @ObservationIgnored var scroller: ScrollHandle?
    /// 上下翻页时先放平，停下来再看鼠标在不在这一排。
    @ObservationIgnored private var quietUntil: CFTimeInterval?
    /// 正看着别的页。
    @ObservationIgnored private var isAway = false
    /// 上次看鼠标下面是谁的时间。
    @ObservationIgnored private var sweptAt: CFTimeInterval = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var link: CADisplayLink?

    init(peak: Double, reach: Double) { wave = DockWave(peak: peak, reach: reach) }

    // MARK: 指到哪儿

    func point(at x: CGFloat?) {
        pointer = x
        if x == nil { PosterNavigator.shared.leave(self) }
        wake()
    }

    func pick(_ card: CardAnchor, middle: CGFloat) {
        picked = (ObjectIdentifier(card), middle)
        wake()
    }

    /// 换了一张时，新的可能先到，旧的后走。
    func unpick(_ card: CardAnchor) {
        guard picked?.card == ObjectIdentifier(card) else { return }
        picked = nil
        wake()
    }

    func slide(to ends: ClosedRange<CGFloat>) {
        row = ends
        wake()
    }

    func pageMoved() {
        guard pointer != nil || quietUntil != nil else { return }
        quietUntil = CACurrentMediaTime() + 0.12
        wake()
    }

    /// 去了别的页，放平。方向键选中的那张还记着。
    func away() {
        isAway = true
        pointer = nil
        quietUntil = nil
        wake()
    }

    /// 从别的页回来，等海报飞回原位再鼓起来。
    func comeBack() {
        guard isAway else { return }
        quietUntil = CACurrentMediaTime() + 0.55
        wake()
    }

    /// 这一排被收走了。
    func rest() {
        pointer = nil
        picked = nil
        quietUntil = nil
        wake()
    }

    private var aim: CGFloat? {
        guard !isAway else { return nil }
        if let picked { return picked.middle + row.lowerBound }
        return quietUntil == nil && !PosterNavigator.shared.usingKeys ? pointer : nil
    }

    // MARK: 每一帧

    func wake() {
        guard !Motion.isReduced else {
            link?.invalidate()
            link = nil
            if wave.strength != 0 { wave.strength = 0 }
            return
        }
        guard link == nil, aim != nil || wave.strength > 0 || quietUntil != nil else { return }
        speed = 0
        link = (scroller?.scroll?.window?.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        let dt = min(1 / 30, max(1 / 240, link.targetTimestamp - link.timestamp)), now = CACurrentMediaTime()
        if let quietUntil, now > quietUntil {
            self.quietUntil = nil
            isAway = false
            pointer = scroller?.pointer
        }
        var next = wave
        let goal: CGFloat = aim == nil ? 0 : 1
        if let aim {
            // 刚鼓起来时直接从鼠标的位置开始；之后跟得很紧，键盘选片时慢一点，看得出是滑过去的。
            let follow = picked == nil ? 0.018 : 0.075
            next.center = wave.strength < 0.02 ? aim : aim + (wave.center - aim) * exp(-dt / follow)
            if abs(next.center - aim) < 0.05 { next.center = aim }
        }
        let omega = 2 * .pi / (goal == 1 ? 0.4 : 0.46), gap = wave.strength - goal, push = speed + omega * gap, decay = exp(-omega * dt)
        next.strength = goal + (gap + push * dt) * decay
        speed = (speed - omega * push * dt) * decay
        if abs(next.strength - goal) < 0.002, abs(speed) < 0.02 {
            next.strength = goal
            speed = 0
        }
        if next != wave { wave = next }
        let isSettled = next.strength == goal && aim.map({ $0 == next.center }) ?? true && quietUntil == nil
        if aim != nil, picked == nil, isSettled || now - sweptAt > 0.05, let scroll = scroller?.scroll {
            sweptAt = now
            PosterNavigator.shared.sweep(self, at: scroll.convert(NSPoint.zero, to: nil).x + next.focus(row: Double(row.lowerBound)...Double(row.upperBound), in: width))
        }
        if isSettled {
            link.invalidate()
            self.link = nil
        }
    }
}

extension EnvironmentValues {
    /// 只有横排里有。
    @Entry var posterLens: PosterLens?
}

private extension GeometryProxy {
    /// 排版的位置不变，只算画在哪儿。
    nonisolated func place(_ wave: DockWave, in width: CGFloat) -> DockWave.Placement {
        let left = frame(in: .named(PosterLens.rail)).minX
        guard wave.strength > 0, let row = bounds(of: .named(PosterLens.row)) else { return .resting }
        return wave.place(left: left, width: size.width, row: (left + row.minX)...(left + row.maxX), in: width)
    }
}

/// 加在图片上：从底边往上鼓起来。
struct LensPicture: ViewModifier {
    @Environment(\.posterLens) private var lens
    func body(content: Content) -> some View {
        if let lens {
            let wave = lens.wave, width = lens.width
            content.visualEffect { [wave, width] view, g in
                let p = g.place(wave, in: width)
                return view.scaleEffect(p.scale, anchor: .bottomLeading).offset(x: p.shift)
            }
        } else { content }
    }
}

/// 加在图片下面的字上：只跟着让开，字号不变。
struct LensCaption: ViewModifier {
    @Environment(\.posterLens) private var lens
    func body(content: Content) -> some View {
        if let lens {
            let wave = lens.wave, width = lens.width
            content.visualEffect { [wave, width] view, g in view.offset(x: g.place(wave, in: width).shift) }
        } else { content }
    }
}

/// 只在方向键选中的那张里出现，告诉放大镜它在这一排的哪儿。
struct LensPick: View {
    let lens: PosterLens
    let card: CardAnchor
    var body: some View {
        Color.clear.allowsHitTesting(false)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PosterLens.row)).midX } action: { lens.pick(card, middle: $0) }
            .onDisappear { lens.unpick(card) }
    }
}

/// 加在这一排的标题和箭头上：海报鼓上来时让开。
struct LensHeading: ViewModifier {
    let lens: PosterLens
    let height: CGFloat
    func body(content: Content) -> some View {
        let wave = lens.wave
        content.visualEffect { [wave, height] view, g in
            let f = g.frame(in: .named(PosterLens.rail)), up = wave.swell(over: f.minX...max(f.minX, f.maxX)) * height
            return view.opacity(1 - min(1, max(0, (up - 8) / 14)))
        }
    }
}

/// 一排的标题行。高度固定，里面变淡时不影响外面的排版。
struct LensHeader<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Color.clear.frame(height: 32)
            .overlay { content.frame(maxWidth: .infinity, alignment: .leading) }
            .padding(.horizontal, Theme.margin)
    }
}

/// 加在横排的滚动区上：把鼠标、方向键和滑动的情况告诉放大镜。
struct LensField: ViewModifier {
    let lens: PosterLens
    @EnvironmentObject private var model: AppModel
    @Environment(\.posterScope) private var scope

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                if case .active(let at) = phase { lens.point(at: at.x) } else { lens.point(at: nil) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { _ in lens.pageMoved() }
            .onChange(of: PosterNavigator.shared.usingKeys) { lens.wake() }
            .onChange(of: model.scope == scope) { $1 ? lens.comeBack() : lens.away() }
            .onAppear { if model.scope == scope { lens.comeBack() } }
            .onDisappear { lens.rest() }
    }
}

/// 加在一整排上。
struct LensRow: ViewModifier {
    let lens: PosterLens
    let scroller: ScrollHandle
    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(PosterLens.rail))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lens.width = $0 }
            .onAppear { lens.scroller = scroller }
    }
}

/// 加在一排的内容上。
struct LensContent: ViewModifier {
    let lens: PosterLens
    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(PosterLens.row))
            .environment(\.posterLens, lens)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PosterLens.rail)) } action: { lens.slide(to: $0.minX...max($0.minX, $0.maxX)) }
    }
}

/// 在首页大图上左右拨，下面第一排跟着动，不用先把鼠标移到海报上。
@MainActor final class HeroSwipe {
    static let shared = HeroSwipe()
    weak var rail: ScrollHandle?
    private weak var target: NSScrollView?
    private var isDecided = true

    /// 返回 true 表示这一下已经交给海报排了。
    func take(_ event: NSEvent, isHome: Bool) -> Bool {
        guard event.phase != [] || event.momentumPhase != [] else { return false }
        if event.phase == .mayBegin || event.phase == .began {
            target = nil
            isDecided = false
        }
        var event = event
        if !isDecided, event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 {
            isDecided = true
            guard isHome, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY), let scroll = rail?.scroll, scroll.window === event.window else { return false }
            let place = scroll.convert(scroll.bounds, to: nil)
            guard place.maxY > 0, event.locationInWindow.y > place.maxY else { return false }
            target = scroll
            // 从中间接手的，补一个开头，滚动区才知道手指放上来了。
            if event.phase != .began, let copy = event.cgEvent?.copy() {
                copy.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
                event = NSEvent(cgEvent: copy) ?? event
            }
        }
        guard let target else { return false }
        target.scrollWheel(with: event)
        return true
    }
}
