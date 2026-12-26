import AppKit
import LocalCinemaCore
import SwiftUI
import UniformTypeIdentifiers

enum Theme {
    static let base = Color(red: 0.066, green: 0.060, blue: 0.074)
    static let accent = Color(red: 0.95, green: 0.36, blue: 0.24)
    static let star = Color(red: 0.98, green: 0.78, blue: 0.32)
    static let corner: CGFloat = 12
    static let margin: CGFloat = 56

    static func display(_ size: CGFloat) -> Font { .custom("STSongti-SC-Black", size: size) }

    /// 从背景图取主色，压暗后当作整页底色。
    static func tint(from image: CGImage) -> Color {
        let w = 32, h = 18
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // 按色相分组投票，鲜艳的像素票数多；直接求平均会得到灰色。
        var votes = [Double](repeating: 0, count: 18), hues = votes
        for i in stride(from: 0, to: px.count, by: 4) {
            let c = NSColor(srgbRed: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255, blue: CGFloat(px[i + 2]) / 255, alpha: 1)
            let weight = Double(c.saturationComponent * c.saturationComponent * c.brightnessComponent)
            let bin = min(17, Int(c.hueComponent * 18))
            votes[bin] += weight
            hues[bin] += weight * Double(c.hueComponent)
        }
        guard let best = votes.indices.max(by: { votes[$0] < votes[$1] }), votes[best] > 0 else { return base }
        let strength = votes[best] / Double(w * h)
        return Color(hue: hues[best] / votes[best], saturation: min(0.52, 0.28 + strength * 4), brightness: 0.14)
    }
}

enum Format {
    static func duration(_ seconds: Double) -> String {
        if seconds < 60 { return "不到 1 分钟" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(minutes) 分钟" }
        return minutes % 60 == 0 ? "\(minutes / 60) 小时" : "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

/// 海报墙来回滑时，看过的海报马上就有，不用再淡入一次。
@MainActor private enum CardMemory {
    final class Key: NSObject {
        let request: ArtRequest, revision: Int
        init(_ request: ArtRequest, _ revision: Int) { self.request = request; self.revision = revision }
        override var hash: Int { request.hashValue ^ revision }
        override func isEqual(_ other: Any?) -> Bool { (other as? Key).map { $0.request == request && $0.revision == revision } ?? false }
    }
    static let images: NSCache<Key, CGImage> = {
        let cache = NSCache<Key, CGImage>()
        cache.totalCostLimit = 160 << 20
        return cache
    }()
}

struct Artwork: View {
    @EnvironmentObject private var model: AppModel
    let request: ArtRequest
    var onLoad: ((CGImage) -> Void)?
    @State private var loaded: CGImage?

    private struct Key: Hashable { var request: ArtRequest; var revision: Int; var available: Bool }
    private var memoryKey: CardMemory.Key { .init(request, model.artRevision) }

    var body: some View {
        let image = loaded ?? (request.isCard ? CardMemory.images.object(forKey: memoryKey) : nil)
        Color.clear
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill().allowsHitTesting(false).transition(.opacity)
                } else if request.kind != .backdrop {
                    ZStack {
                        LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom)
                        if request.kind == .portrait { Image(systemName: "person.fill").font(.system(size: 34)).foregroundStyle(.white.opacity(0.28)) }
                        else { Text(request.title).font(request.style?.font(24) ?? Theme.display(request.kind == .poster ? 24 : 16)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.55)).padding(14) }
                    }
                }
            }
            .clipped()
            // 裁掉的部分不能响应点击，否则会挡住旁边的卡片。
            .contentShape(Rectangle())
            .task(id: Key(request: request, revision: model.artRevision, available: model.problem == nil)) {
                let key = memoryKey, start = Date()
                guard let image = await model.artwork.image(for: request, root: model.availableRoot), !Task.isCancelled else { return }
                if request.isCard { CardMemory.images.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
                // 内存里现成的直接显示，要读硬盘的才淡入。
                if Date().timeIntervalSince(start) < 0.05 { loaded = image } else { withAnimation(.easeOut(duration: 0.35)) { loaded = image } }
                onLoad?(image)
            }
            .modifier(LandingSpots(request: request))
    }
}

private struct LandingSpots: ViewModifier {
    let request: ArtRequest
    func body(content: Content) -> some View {
        if !request.isCard, request.kind == .backdrop || request.kind == .poster { content.modifier(LandingSpot(kind: request.kind)) } else { content }
    }
}

struct ProgressBar: View {
    var fraction: Double
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.28))
                .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: max(height, g.size.width * fraction)) }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("观看进度")
        .accessibilityValue("\(Int(fraction * 100))%")
    }
}

/// 参考电视端的按钮：白色主按钮，半透明次要按钮。
struct PlayButtonStyle: ButtonStyle {
    var height: CGFloat = 52
    /// 两头是圆的，和详情页的按钮一样。
    var isCapsule = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, height: height, isCapsule: isCapsule, enabled: enabled) }
    private struct Inner: View {
        let configuration: Configuration
        let height: CGFloat
        let isCapsule: Bool
        let enabled: Bool
        @State private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: height > 44 ? 17 : 15, weight: .semibold))
                .foregroundStyle(Color(white: 0.08))
                .frame(maxWidth: .infinity).frame(height: height)
                .background(.white.opacity(enabled ? (hovering ? 1 : 0.92) : 0.4), in: buttonShape(height, isCapsule: isCapsule))
                .scaleEffect(configuration.isPressed ? 0.98 : hovering && enabled ? 1.015 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

private func buttonShape(_ height: CGFloat, isCapsule: Bool) -> RoundedRectangle {
    isCapsule ? RoundedRectangle(cornerRadius: height / 2, style: .circular) : RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
}

struct GlassButtonStyle: ButtonStyle {
    var height: CGFloat = 42
    var isCapsule = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, height: height, isCapsule: isCapsule) }
    private struct Inner: View {
        let configuration: Configuration
        let height: CGFloat
        let isCapsule: Bool
        @State private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(.white.opacity(configuration.isPressed ? 0.30 : hovering ? 0.24 : 0.14), in: buttonShape(height, isCapsule: isCapsule))
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// 海报和剧照卡片共用的悬停效果，方向键选中时也一样。
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration) }
    private struct Inner: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.cardAnchor) private var anchor
        var body: some View {
            // 用键盘时，鼠标底下那张不亮。
            let lit = anchor?.isSelected == true || hovering && !PosterNavigator.shared.usingKeys
            configuration.label
                .environment(\.cardHovering, lit)
                .scaleEffect(configuration.isPressed ? 0.985 : lit ? 1.03 : 1)
                .animation(.spring(duration: 0.28, bounce: 0), value: lit)
                .onHover { hovering = $0 }
        }
    }
}

private struct CardHoveringKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var cardHovering: Bool {
        get { self[CardHoveringKey.self] }
        set { self[CardHoveringKey.self] = newValue }
    }
}

struct CardFrame: ViewModifier {
    @Environment(\.cardHovering) private var hovering
    var dropTargeted = false
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(dropTargeted ? Theme.accent : .white.opacity(hovering ? 0.85 : 0.10), lineWidth: dropTargeted ? 3 : hovering ? 2 : 1)
            }
            .shadow(color: .black.opacity(hovering ? 0.5 : 0.3), radius: hovering ? 22 : 10, y: hovering ? 12 : 5)
    }
}

struct WatchedBadge: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(white: 0.08))
            .frame(width: 24, height: 24).background(.white, in: Circle()).accessibilityLabel("已看完")
    }
}

/// 从访达或浏览器拖进来的图片。只读取拖拽里自带的图片数据，不会去下载网址。
enum ImageDrop {
    static let types: [UTType] = [.fileURL, .image]

    static func load(_ providers: [NSItemProvider], _ completion: @escaping @MainActor (Data) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        let finish: @Sendable (Data?) -> Void = { data in if let data { Task { @MainActor in completion(data) } } }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in finish(url.flatMap { try? Data(contentsOf: $0) }) }
            return true
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in finish(data) }
            return true
        }
        return false
    }
}

struct ArtworkMenu: View {
    @EnvironmentObject private var model: AppModel
    let ownerID: String
    var body: some View {
        Button("选择海报图片…") { model.chooseArtwork(ownerID: ownerID, kind: .poster) }
        Button("选择背景图片…") { model.chooseArtwork(ownerID: ownerID, kind: .backdrop) }
        Button("选择片名图片…") { model.chooseArtwork(ownerID: ownerID, kind: .logo) }
        Button("恢复自动图片") { model.resetArtwork(ownerID: ownerID) }
    }
}
