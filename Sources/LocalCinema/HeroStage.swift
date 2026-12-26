import AppKit
import LocalCinemaCore
import SwiftUI

/// 首页大图现在放的是哪一部。单独放一处，换片时只有大图和文字重画，下面的海报不动。
@MainActor @Observable final class HeroStage {
    struct Picture: Equatable {
        var id: String
        var image: CGImage
        static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.image === b.image }
    }

    private(set) var itemID: String?
    private(set) var picture: Picture?
    private(set) var tint = Theme.base

    @ObservationIgnored private var aiming: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// 还没人碰过，跟着“继续观看”的第一部走。
    @ObservationIgnored private var isResting = true
    @ObservationIgnored private var picker = ShufflePicker()
    @ObservationIgnored private var upcoming: ShelfItem?

    func rest(on item: ShelfItem?, in model: AppModel) {
        guard isResting || itemID.flatMap(model.item) == nil else { return }
        isResting = true
        aiming?.cancel()
        if let item { show(item, in: model) } else { itemID = nil; picture = nil; tint = Theme.base }
    }

    /// 快速划过一排海报时不跟着闪，停住一小会儿才换。
    func aim(_ item: ShelfItem, in model: AppModel) {
        aiming?.cancel()
        guard item.id != itemID else { return }
        aiming = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            isResting = false
            show(item, in: model)
        }
    }

    /// 换了图片或者片库重新连上时，再取一次。
    func reload(in model: AppModel) { if let item = itemID.flatMap(model.item) { load(item, in: model) } }

    private func show(_ item: ShelfItem, in model: AppModel) {
        guard item.id != itemID else { return }
        withAnimation(.easeOut(duration: 0.16)) { itemID = item.id }
        load(item, in: model)
    }

    private func load(_ item: ShelfItem, in model: AppModel) {
        loading?.cancel()
        loading = Task {
            let image = await model.artwork.image(for: .backdrop(item), root: model.availableRoot)
            let color = await Task.detached(priority: .userInitiated) { image.map(Theme.tint(from:)) ?? Theme.base }.value
            guard !Task.isCancelled else { return }
            picture = image.map { Picture(id: item.id, image: $0) }
            withAnimation(.easeInOut(duration: 0.6)) { tint = color }
        }
    }

    // MARK: 随便看看

    func canRoll(in model: AppModel) -> Bool { model.shelf.contains { $0.id != itemID && $0.category != .music && model.state(of: $0).status != .watched } }

    func roll(in model: AppModel) {
        let pool = ShufflePicker.pool(model.shelf, state: model.state)
        let ready = upcoming.flatMap { next in pool.first { $0.id == next.id && $0.id != itemID } }
        guard let pick = ready ?? picker.next(from: pool, current: itemID) else { return }
        aiming?.cancel()
        isResting = false
        show(pick, in: model)
        upcoming = nil
        prepareRoll(in: model)
    }

    /// 提前挑好下一部并把剧照读进来，点下去马上就换。
    func prepareRoll(in model: AppModel) {
        guard upcoming == nil, let next = picker.next(from: ShufflePicker.pool(model.shelf, state: model.state), current: itemID) else { return }
        upcoming = next
        Task { _ = await model.artwork.image(for: .backdrop(next), root: model.availableRoot) }
    }
}

extension EnvironmentValues {
    /// 只有首页里有。
    @Entry var heroStage: HeroStage?
}

/// 大图本身。淡入和缓慢推近都交给系统合成器，不占主线程。
struct HeroBackdrop: NSViewRepresentable {
    let picture: HeroStage.Picture?

    func makeNSView(context: Context) -> Canvas { Canvas() }
    func updateNSView(_ view: Canvas, context: Context) { view.show(picture) }

    final class Canvas: NSView {
        private var shown: HeroStage.Picture?
        private var sheets: [CALayer] = []

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
        }
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for sheet in sheets { place(sheet) }
            CATransaction.commit()
        }

        private func place(_ sheet: CALayer) {
            sheet.bounds = CGRect(origin: .zero, size: bounds.size)
            sheet.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }

        func show(_ picture: HeroStage.Picture?) {
            guard picture != shown else { return }
            let first = shown == nil
            shown = picture
            let old = sheets
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in
                // 新的一张完全盖住以后，旧的才撤掉，中间不会露出底色。
                self?.sheets.removeAll { sheet in old.contains { $0 === sheet } }
                old.forEach { $0.removeFromSuperlayer() }
            }
            if let picture {
                let sheet = CALayer()
                sheet.contents = picture.image
                sheet.contentsGravity = .resizeAspectFill
                place(sheet)
                layer?.addSublayer(sheet)
                sheets.append(sheet)
                animate(sheet, "opacity", from: 0, to: 1, duration: first ? 0.35 : 0.5, curve: CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1))
                if !Motion.isReduced {
                    if !first { animate(sheet, "transform.scale", from: 1.035, to: 1, duration: 0.9, curve: CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)) }
                    drift(sheet)
                }
            } else {
                for sheet in old { sheet.opacity = 0; animate(sheet, "opacity", from: 1, to: 0, duration: 0.4) }
            }
            CATransaction.commit()
        }

        private func animate(_ sheet: CALayer, _ key: String, from: Double, to: Double, duration: Double, curve: CAMediaTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)) {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.duration = duration
            a.timingFunction = curve
            a.fillMode = .backwards
            sheet.add(a, forKey: key)
        }

        /// 停下来两秒多以后，用二十秒推近一点点。单独一笔事务，不拖住旧图的撤换。
        private func drift(_ sheet: CALayer) {
            Task { @MainActor [weak self, weak sheet] in
                try? await Task.sleep(for: .seconds(2.4))
                guard let self, let sheet, self.sheets.last === sheet, self.window != nil else { return }
                let a = CABasicAnimation(keyPath: "transform.scale")
                a.fromValue = 1
                a.toValue = 1.045
                a.duration = 20
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.fillMode = .forwards
                a.isRemovedOnCompletion = false
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
                sheet.add(a, forKey: "drift")
            }
        }
    }
}
