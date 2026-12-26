import AppKit
import LocalCinemaCore
import SwiftUI

/// 海报放大进详情页、返回时缩回去。飞的是一层单独的图，动画交给系统合成器，详情页排版再慢也不会掉帧。
@MainActor @Observable final class PosterFlight {
    static let shared = PosterFlight()

    /// 刚打开的一小会儿不接收点击，双击海报时第二下不会点到详情页里。
    private(set) var isTakingOff = false

    /// 从哪张海报打开的，按详情页的层数记。
    @MainActor private final class Origin {
        let item: ShelfItem
        let scope: PosterScope
        weak var anchor: CardAnchor?
        let poster: CGImage
        var backdrop: CGImage?
        var plane: PosterPlane?
        /// 详情页还没排好，图先留着。
        var isWaiting = false
        init(item: ShelfItem, anchor: CardAnchor, poster: CGImage) { self.item = item; scope = anchor.scope; self.anchor = anchor; self.poster = poster }
        /// 专辑页左边就是封面，直接落在封面上；影视化进满屏的剧照。
        var landing: ArtKind { item.category == .music ? .poster : .backdrop }
    }
    private struct Spot: Hashable { var scope: PosterScope; var kind: ArtKind }

    @ObservationIgnored fileprivate weak var host: NSView?
    @ObservationIgnored private var origins: [Int: Origin] = [:]
    /// 正在缩回去的。
    @ObservationIgnored private var returning: [Origin] = []
    @ObservationIgnored private var spots: [Spot: (owner: UUID, proxy: GeometryProxy)] = [:]
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var prepared: (id: String, image: CGImage)?

    // MARK: 详情页里的落点

    func setSpot(_ proxy: GeometryProxy, scope: PosterScope, kind: ArtKind, owner: UUID) {
        spots[Spot(scope: scope, kind: kind)] = (owner, proxy)
        guard case .detail(let depth) = scope, let origin = origins[depth], origin.isWaiting, origin.landing == kind else { return }
        origin.isWaiting = false
        // 这一轮排版提交以后，详情页才开始淡入。
        DispatchQueue.main.async { self.touchDown(origin, depth: depth) }
    }
    func removeSpot(scope: PosterScope, kind: ArtKind, owner: UUID) {
        let spot = Spot(scope: scope, kind: kind)
        if spots[spot]?.owner == owner { spots[spot] = nil }
    }

    private func landingFrame(_ origin: Origin, depth: Int) -> CGRect? {
        spots[Spot(scope: .detail(depth), kind: origin.landing)]?.proxy.frame(in: .global).nonEmpty
    }

    /// 详情页还没排好时先朝大概的位置飞，排好再微调。
    private func guess(_ origin: Origin, in size: CGSize) -> CGRect {
        let cover = min(340, max(230, size.width * 0.215))
        return origin.landing == .poster ? CGRect(x: Theme.margin, y: 104, width: cover, height: cover) : CGRect(x: 0, y: 0, width: size.width, height: max(size.width * 9 / 16, 540, size.height - 300))
    }

    // MARK: 打开

    /// 鼠标停在海报上时先把剧照读进内存，点下去时已经准备好。要从视频里截帧的不提前做。
    func prepare(_ item: ShelfItem, in model: AppModel) {
        preparing?.cancel()
        let request = ArtRequest.backdrop(item)
        guard item.category != .music, request.video == nil || request.catalogID != nil else { return }
        preparing = Task {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let image = await model.artwork.image(for: request, root: model.availableRoot), !Task.isCancelled else { return }
            prepared = (item.id, image)
        }
    }

    func open(_ item: ShelfItem, from anchor: CardAnchor, in model: AppModel) {
        guard !isTakingOff else { return }
        let depth = model.path.count + 1
        PosterNavigator.shared.lastOpened = anchor
        if !Motion.isReduced, let host, let poster = anchor.image, let frame = anchor.frame {
            // 起飞的全部改动一次交出去，中间状态不能漏出一帧。
            CATransaction.begin()
            drop(depth)
            let origin = Origin(item: item, anchor: anchor, poster: poster)
            origins[depth] = origin
            let plane = takeBack(anchor) ?? PosterPlane(in: host, frame: frame, poster: poster, showsPoster: true)
            plane.isReturning = false
            origin.plane = plane
            origin.isWaiting = true
            let cover = origin.landing == .poster
            plane.fly(to: guess(origin, in: host.bounds.size), radius: cover ? Theme.corner : 0)
            if let prepared, prepared.id == item.id { origin.backdrop = prepared.image; plane.show(backdrop: prepared.image) }
            CATransaction.commit()
            // 先让图飞起来，再去排详情页。
            CATransaction.flush()
            anchor.isLifted = true
            if !cover, origin.backdrop == nil {
                Task {
                    guard let image = await model.artwork.image(for: .backdrop(item), root: model.availableRoot) else { return }
                    origin.backdrop = image
                    // 已经掉头往回飞的不用再换图。
                    if origin.plane === plane, !plane.isReturning { plane.show(backdrop: image) }
                }
            }
            plane.after(0.7) { [weak self] in
                origin.isWaiting = false
                self?.touchDown(origin, depth: depth)
            }
        }
        model.open(item.id)
    }

    /// 详情页已经在下面淡入了：对准真正的位置，然后让开。
    private func touchDown(_ origin: Origin, depth: Int) {
        guard let plane = origin.plane, !plane.isReturning else { return }
        CATransaction.begin()
        defer { CATransaction.commit() }
        let cover = origin.landing == .poster
        if let real = landingFrame(origin, depth: depth) { plane.fly(to: real, radius: cover ? Theme.corner : 0, duration: 0.36) }
        // 封面落稳了再换成页面里的那张；剧照边放大边化进去。
        let delay = cover ? 0.42 : 0.08, duration = cover ? 0.12 : 0.28
        plane.fade(to: 0, delay: delay, duration: duration)
        plane.after(delay + duration + 0.04) {
            plane.remove()
            if origin.plane === plane { origin.plane = nil }
        }
    }

    /// 还没缩完又点了：同一张就从半路掉头，别的赶紧让开。
    private func takeBack(_ anchor: CardAnchor) -> PosterPlane? {
        var same: PosterPlane?
        for origin in returning {
            if origin.anchor === anchor, same == nil { same = origin.plane } else { discard(origin) }
        }
        returning = []
        return same
    }

    // MARK: 返回

    func pathChanged(from old: [String], to new: [String], model: AppModel) {
        if new.count > old.count {
            if origins[new.count]?.item.id != new.last { drop(new.count) }
            isTakingOff = true
            settling?.cancel()
            settling = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { isTakingOff = false }
            }
            return
        }
        settling?.cancel()
        isTakingOff = false
        for depth in origins.keys.filter({ $0 > new.count }) {
            if depth == old.count, depth == new.count + 1, let origin = origins[depth], land(origin, depth: depth, scope: model.scope) { origins[depth] = nil } else { drop(depth) }
        }
    }

    private func land(_ origin: Origin, depth: Int, scope: PosterScope) -> Bool {
        let navigator = PosterNavigator.shared
        guard !Motion.isReduced, let host, scope == origin.scope else { return false }
        // 页面重建过的话，原来那张卡片换成了新的一张。
        if let old = origin.anchor, !navigator.isVisible(old) { old.isLifted = false }
        guard let anchor = origin.anchor.flatMap({ navigator.isVisible($0) ? $0 : nil }) ?? navigator.visibleCard(origin.item.id, in: scope), let home = anchor.frame else { return false }
        CATransaction.begin()
        defer { CATransaction.commit() }
        let plane: PosterPlane
        if let flying = origin.plane { plane = flying } else {
            let cover = origin.landing == .poster
            let start = landingFrame(origin, depth: depth) ?? guess(origin, in: host.bounds.size)
            guard start.intersects(host.bounds) else { return false }
            plane = PosterPlane(in: host, frame: start, poster: origin.poster, showsPoster: cover || origin.backdrop == nil, radius: cover ? Theme.corner : 0)
            origin.plane = plane
            if let backdrop = origin.backdrop { plane.show(backdrop: backdrop, animated: false) }
            if !cover { plane.fade(from: 0) }
        }
        plane.isReturning = true
        origin.isWaiting = false
        plane.fade(to: 1, duration: 0.1)
        plane.showPoster(delay: 0.05, duration: 0.2)
        plane.fly(to: home, radius: Theme.corner)
        origin.anchor = anchor
        anchor.isLifted = true
        returning.append(origin)
        plane.after(0.5) { [weak self] in
            self?.returning.removeAll { $0 === origin }
            self?.discard(origin)
        }
        return true
    }

    private func drop(_ depth: Int) {
        if let origin = origins.removeValue(forKey: depth) { discard(origin) }
    }

    /// 原来的海报露出来，飞的那张淡掉。
    private func discard(_ origin: Origin) {
        origin.anchor?.isLifted = false
        guard let plane = origin.plane else { return }
        origin.plane = nil
        plane.fade(to: 0, duration: 0.14)
        plane.after(0.16) { plane.remove() }
    }
}

private extension CGRect {
    var nonEmpty: CGRect? { width > 1 && height > 1 ? self : nil }
}

/// 飞行的那张图：一个圆角框，里面海报盖着剧照。
/// 每次改目标都叠加一段新的弹簧，不打断正在走的，速度是连着的，半路掉头也顺。
@MainActor private final class PosterPlane {
    private let frame = CALayer(), back = CALayer(), face = CALayer()
    var isReturning = false
    /// 每次重新安排收尾，之前安排的就作废。
    private var ending: Task<Void, Never>?

    init(in host: NSView, frame rect: CGRect, poster: CGImage, showsPoster: Bool, radius: CGFloat = Theme.corner) {
        still {
            frame.masksToBounds = true
            frame.cornerCurve = .continuous
            frame.cornerRadius = radius
            for layer in [back, face] {
                layer.contentsGravity = .resizeAspectFill
                frame.addSublayer(layer)
            }
            face.contents = poster
            face.opacity = showsPoster ? 1 : 0
            put(rect)
            host.layer?.addSublayer(frame)
        }
    }

    func remove() {
        ending?.cancel()
        still { frame.removeFromSuperlayer() }
    }

    func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        ending?.cancel()
        ending = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            if !Task.isCancelled { action() }
        }
    }

    // MARK: 动画

    func fly(to rect: CGRect, radius: CGFloat, duration: Double = 0.42) {
        CATransaction.begin()
        defer { CATransaction.commit() }
        let center = frame.position, old = frame.bounds.size, oldRadius = frame.cornerRadius
        still {
            put(rect)
            frame.cornerRadius = radius
        }
        let shift = NSPoint(x: center.x - rect.midX, y: center.y - rect.midY), size = NSSize(width: old.width - rect.width, height: old.height - rect.height)
        guard abs(shift.x) + abs(shift.y) + abs(size.width) + abs(size.height) > 0.5 else { return }
        func spring(_ layer: CALayer, _ key: String, _ from: Any, _ to: Any) {
            let a = CASpringAnimation(perceptualDuration: duration, bounce: 0)
            a.keyPath = key
            a.fromValue = from
            a.toValue = to
            a.isAdditive = true
            // 还没轮到开始的那一帧也按起点画，不会先闪到终点。
            a.fillMode = .backwards
            a.duration = a.settlingDuration
            layer.add(a, forKey: nil)
        }
        spring(frame, "position", shift, NSPoint.zero)
        spring(frame, "cornerRadius", oldRadius - radius, 0)
        for layer in [frame, back, face] { spring(layer, "bounds.size", size, NSSize.zero) }
        for layer in [back, face] { spring(layer, "position", NSPoint(x: size.width / 2, y: size.height / 2), NSPoint.zero) }
    }

    func show(backdrop: CGImage, animated: Bool = true) {
        still { back.contents = backdrop }
        if animated { fade(face, to: 0, delay: 0.03, duration: 0.22) }
    }
    func showPoster(delay: Double, duration: Double) { fade(face, to: 1, delay: delay, duration: duration) }
    func fade(from value: Float) { still { frame.opacity = value } }
    func fade(to value: Float, delay: Double = 0, duration: Double) { fade(frame, to: value, delay: delay, duration: duration) }

    private func fade(_ layer: CALayer, to value: Float, delay: Double, duration: Double) {
        // 透明度叠加会被截在 0 到 1 之间，所以从眼前的值接着走。
        CATransaction.begin()
        defer { CATransaction.commit() }
        let now = layer.presentation()?.opacity ?? layer.opacity, total = delay + duration
        still { layer.opacity = value }
        guard now != value || layer.animation(forKey: "opacity") != nil else { return }
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = delay > 0 ? [now, now, value] : [now, value]
        a.keyTimes = delay > 0 ? [0, NSNumber(value: delay / total), 1] : [0, 1]
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: a.values!.count - 1)
        a.fillMode = .backwards
        a.duration = total
        layer.add(a, forKey: "opacity")
    }

    private func put(_ rect: CGRect) {
        frame.position = CGPoint(x: rect.midX, y: rect.midY)
        for layer in [frame, back, face] { layer.bounds = CGRect(origin: .zero, size: rect.size) }
        for layer in [back, face] { layer.position = CGPoint(x: rect.width / 2, y: rect.height / 2) }
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// 盖在整个窗口上的透明一层，只放飞行的图，不挡鼠标。
struct FlightDeck: NSViewRepresentable {
    let model: AppModel

    final class Deck: NSView {
        var model: AppModel?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            guard let window, let model else { return }
            PosterFlight.shared.host = self
            PosterNavigator.shared.start(model, window: window)
        }
    }

    func makeNSView(context: Context) -> Deck {
        let view = Deck()
        view.wantsLayer = true
        view.model = model
        return view
    }
    func updateNSView(_ view: Deck, context: Context) {}
}

/// 详情页里的大图：登记自己的位置，海报就落在这里。
struct LandingSpot: ViewModifier {
    let kind: ArtKind
    @Environment(\.posterScope) private var scope
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        if case .detail = scope {
            content
                .background { GeometryReader { proxy in note(proxy) } }
                .onDisappear { PosterFlight.shared.removeSpot(scope: scope, kind: kind, owner: owner) }
        } else { content }
    }

    private func note(_ proxy: GeometryProxy) -> Color {
        PosterFlight.shared.setSpot(proxy, scope: scope, kind: kind, owner: owner)
        return .clear
    }
}
