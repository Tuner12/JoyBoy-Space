import AVFoundation
import SwiftUI

/// 进度条上方的画面预览。先给最近的关键帧（约十几毫秒），鼠标停住后再换成准确的那一帧。
@MainActor
final class ScrubPreview: ObservableObject {
    @Published private(set) var image: CGImage?

    /// 换片时重置。退出播放时设为 nil，放开文件，硬盘才能正常推出。
    var asset: AVAsset? {
        didSet {
            work?.cancel()
            work = nil
            [quick, exact].forEach { $0?.cancelAllCGImageGeneration() }
            quick = asset.map { Self.generator($0, tolerance: 6) }
            exact = asset.map { Self.generator($0, tolerance: 0) }
            cache.removeAllObjects()
            wanted = nil
            image = nil
        }
    }

    private var quick: AVAssetImageGenerator?
    private var exact: AVAssetImageGenerator?
    /// 按整秒缓存准确的画面。
    private let cache = NSCache<NSNumber, CGImage>()
    private var wanted: Double?
    private var work: Task<Void, Never>?

    init() { cache.countLimit = 120 }

    func show(at seconds: Double) {
        if let hit = cache.object(forKey: Int(seconds) as NSNumber) {
            wanted = nil
            image = hit
            return
        }
        wanted = seconds
        if work == nil { work = Task { await run() } }
    }

    func hide() {
        wanted = nil
        image = nil
    }

    /// 同一时间只取一张，鼠标移动太快时跳过中间的位置。
    private func run() async {
        while let target = wanted, let quick, let exact, !Task.isCancelled {
            if let frame = try? await quick.image(at: Self.time(target)).image, !Task.isCancelled, wanted != nil { image = frame }
            guard wanted == target else { continue }
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, wanted == target else { continue }
            let frame = try? await exact.image(at: Self.time(target.rounded(.down))).image
            guard !Task.isCancelled else { return }
            if let frame { cache.setObject(frame, forKey: Int(target) as NSNumber) }
            guard wanted == target else { continue }
            if let frame { image = frame }
            wanted = nil
        }
        if !Task.isCancelled { work = nil }
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }

    private static func generator(_ asset: AVAsset, tolerance: Double) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 512, height: 512)
        g.requestedTimeToleranceBefore = time(tolerance)
        g.requestedTimeToleranceAfter = time(tolerance)
        return g
    }
}

struct Scrubber: View {
    @ObservedObject var controller: PlayerController
    let height: CGFloat
    /// 能点到的范围比看上去高一点。
    private static let reach: CGFloat = 6
    @State private var hoverX: CGFloat?
    @State private var drag: Drag?

    private struct Drag {
        /// 按在圆点边缘时，圆点中心和鼠标的距离。保持住它，按下时圆点就不会跳一下。
        var grabOffset: CGFloat
        var onKnob: Bool
        var moved = false
    }

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let fraction = controller.duration > 0 ? min(1, max(0, controller.position / controller.duration)) : 0
            let dragging = controller.scrubOrigin != nil
            let active = hoverX != nil || dragging
            let thickness: CGFloat = active ? 8 : 4
            let knob: CGFloat = dragging ? 18 : 14
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.28))
                    if let hoverX, !dragging { Rectangle().fill(.white.opacity(0.3)).frame(width: hoverX) }
                    Rectangle().fill(Theme.accent).frame(width: w * fraction)
                }
                .frame(height: thickness).clipShape(Capsule())
                Circle().fill(.white).shadow(color: .black.opacity(0.4), radius: 4, y: 1)
                    .frame(width: knob, height: knob).offset(x: w * fraction - knob / 2)
                    .scaleEffect(active ? 1 : 0.4, anchor: UnitPoint(x: fraction, y: 0.5)).opacity(active ? 1 : 0)
            }
            .frame(height: height).frame(maxHeight: .infinity, alignment: .bottom)
            .animation(.spring(duration: 0.25, bounce: 0), value: active)
            .contentShape(Rectangle())
            .overlay(alignment: .bottomLeading) {
                if let hoverX, controller.duration > 0 {
                    PreviewBubble(preview: controller.preview, seconds: controller.duration * hoverX / w, origin: dragging ? controller.scrubOrigin : nil)
                        // 垫高一个进度条的高度，气泡就浮在进度条上方。
                        .padding(.bottom, height + 4)
                        .offset(x: min(max(0, hoverX - PreviewBubble.width / 2), max(0, w - PreviewBubble.width)))
                        .allowsHitTesting(false)
                }
            }
            .onContinuousHover { phase in
                guard drag == nil else { return }
                if case .active(let p) = phase { hoverX = min(max(0, p.x), w) } else { hoverX = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in changed(v, width: w, knobX: w * fraction) }
                .onEnded { v in ended(v, size: g.size) })
        }
        .frame(height: height + Self.reach).padding(.top, -Self.reach)
        .onChange(of: hoverX) { _, x in if x == nil { controller.preview.hide() } }
        .onDisappear { controller.preview.hide() }
        .accessibilityElement().accessibilityLabel("播放进度").accessibilityValue(Format.clock(controller.position))
        .accessibilityAdjustableAction { controller.skip($0 == .increment ? 10 : -10) }
    }

    private func changed(_ v: DragGesture.Value, width: CGFloat, knobX: CGFloat) {
        if drag == nil {
            let onKnob = abs(v.startLocation.x - knobX) <= 10
            drag = Drag(grabOffset: onKnob ? knobX - v.startLocation.x : 0, onKnob: onKnob)
            controller.beginScrub(at: onKnob ? nil : controller.duration * min(1, max(0, v.startLocation.x / width)))
        }
        // 按 Esc 取消以后，松手之前的移动都不算。
        guard let drag, controller.scrubOrigin != nil else { return }
        let x = min(max(0, v.location.x + drag.grabOffset), width)
        hoverX = x
        // 点一下时手难免抖一两个像素，不当成拖动。
        guard drag.moved || abs(v.translation.width) >= 3 else { return }
        self.drag?.moved = true
        controller.scrub(to: controller.duration * x / width)
    }

    private func ended(_ v: DragGesture.Value, size: CGSize) {
        if let drag {
            let x = min(max(0, v.location.x + drag.grabOffset), size.width)
            controller.endScrub(at: drag.onKnob && !drag.moved ? nil : controller.duration * x / size.width)
        }
        drag = nil
        hoverX = CGRect(origin: .zero, size: size).contains(v.location) ? v.location.x : nil
    }
}

private struct PreviewBubble: View {
    static let width: CGFloat = 248
    @ObservedObject var preview: ScrubPreview
    let seconds: Double
    /// 拖动前的位置，用来显示往前或往后挪了多少。
    let origin: Double?

    var body: some View {
        VStack(spacing: 8) {
            // 高度要写死：外面只给进度条那么高的空间，按比例自适应会被压扁。
            Color(white: 0.1)
                .frame(width: Self.width, height: Self.width / (preview.image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 16 / 9))
                .overlay { if let image = preview.image { Image(decorative: image, scale: 1).resizable().interpolation(.medium) } }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                .shadow(color: .black.opacity(0.55), radius: 14, y: 5)
            HStack(spacing: 8) {
                Text(Format.clock(seconds)).font(.system(size: 15, weight: .bold))
                if let origin, abs(seconds - origin) >= 1 {
                    Text((seconds > origin ? "+" : "−") + Format.clock(abs(seconds - origin))).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .monospacedDigit()
            .padding(.horizontal, 11).padding(.vertical, 4).background(.black.opacity(0.7), in: Capsule())
        }
        .fixedSize()
        .onAppear { preview.show(at: seconds) }
        .onChange(of: seconds) { _, t in preview.show(at: t) }
    }
}
