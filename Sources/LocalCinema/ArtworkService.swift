import AppKit
import AVFoundation
import CoreImage
import CryptoKit
import ImageIO
import LocalCinemaCore
import SwiftUI
import UniformTypeIdentifiers
import Vision

enum ArtKind: String, Hashable, CaseIterable {
    case poster, backdrop, thumbnail, logo, portrait
    /// 片名艺术字是透明底的，只能存 PNG。
    var fileExtension: String { self == .logo ? "png" : "jpg" }
}

struct ArtRequest: Hashable {
    var ownerID: String
    var kind: ArtKind
    var title: String
    var year: Int?
    /// 片库里现成的图片。
    var image: MediaFile?
    /// 没有现成图片时，从这个视频里截帧。
    var video: MediaFile?
    /// 对应片单里的哪一条，片单的图片按它存。
    var catalogID: String?
    /// 海报墙上的小图，读进来时缩小，几百张也不占多少内存。
    var isCard = false
    /// 没有图片时，用这个字体把片名写在占位的卡片上。
    var style: TitleStyle?

    static func card(_ i: ShelfItem) -> ArtRequest { with(i, .poster) { $0.isCard = true } }
    static func poster(_ i: ShelfItem) -> ArtRequest { with(i, .poster) { _ in } }
    static func backdrop(_ i: ShelfItem) -> ArtRequest { with(i, .backdrop) { _ in } }
    static func logo(_ i: ShelfItem) -> ArtRequest { with(i, .logo) { _ in } }

    private static func with(_ i: ShelfItem, _ kind: ArtKind, _ change: (inout ArtRequest) -> Void) -> ArtRequest {
        var r: ArtRequest
        switch (i.content, kind) {
        case (.movie(let m), .poster): r = .poster(m)
        case (.movie(let m), .logo): r = .logo(m)
        case (.movie(let m), _): r = .backdrop(m)
        case (.series(let s), .poster): r = .poster(s)
        case (.series(let s), .logo): r = .logo(s)
        case (.series(let s), _): r = .backdrop(s)
        case (.album(let a), _): r = .init(ownerID: i.id, kind: kind, title: i.title, image: kind == .poster ? a.cover : nil)
        case (.none, _): r = .init(ownerID: i.id, kind: kind, title: i.title, year: i.year)
        }
        r.catalogID = i.entry?.id
        r.style = TitleStyle.pick(for: i)
        change(&r)
        return r
    }

    static func poster(_ s: Series) -> ArtRequest { .init(ownerID: s.id, kind: .poster, title: s.title, year: s.year, image: s.poster, video: s.watchOrder.first?.file) }
    static func backdrop(_ s: Series) -> ArtRequest { .init(ownerID: s.id, kind: .backdrop, title: s.title, year: s.year, image: s.backdrop, video: s.watchOrder.first?.file) }
    static func poster(_ m: Movie) -> ArtRequest { .init(ownerID: m.id, kind: .poster, title: m.title, year: m.year, image: m.poster, video: m.file) }
    static func backdrop(_ m: Movie) -> ArtRequest { .init(ownerID: m.id, kind: .backdrop, title: m.title, year: m.year, image: m.backdrop, video: m.file) }
    static func logo(_ s: Series) -> ArtRequest { .init(ownerID: s.id, kind: .logo, title: s.title, image: s.logo) }
    static func logo(_ m: Movie) -> ArtRequest { .init(ownerID: m.id, kind: .logo, title: m.title, image: m.logo) }
    static func portrait(_ p: Person) -> ArtRequest { .init(ownerID: "person:\(p.name)", kind: .portrait, title: p.name) }
    static func thumbnail(_ e: Episode) -> ArtRequest { .init(ownerID: e.id, kind: .thumbnail, title: e.displayTitle, image: e.thumbnail, video: e.file) }
}

/// 图片的来源依次是：用户拖进来的、片库里的 poster.jpg 等、软件自带的、片单的、从视频截帧生成的。全部缓存在本机，不写回硬盘。
actor ArtworkService {
    private let paths: AppPaths
    private let memory = NSCache<NSString, CGImage>()
    private var running: [String: Task<CGImage?, Never>] = [:]
    /// 截帧要读外接硬盘，一次只做一个。
    private var lastGeneration: Task<Void, Never>?

    init(paths: AppPaths) {
        self.paths = paths
        memory.totalCostLimit = 400 << 20
    }

    func image(for request: ArtRequest, root: URL?) async -> CGImage? {
        // 滑得快时，排到队前就已经划走的不用再读。
        if Task.isCancelled { return nil }
        if let image = cached(customURL(request.ownerID, request.kind)) { return image }
        if let source = request.image {
            let url = generatedURL("disk|\(source.fingerprint)|\(request.kind.rawValue)", request.kind)
            if let image = cached(url) { return image }
            if let root, let image = Self.downsample(source.url(in: root), maxPixel: request.kind.maxPixel) {
                Self.write(image, to: url)
                remember(image, url)
                return image
            }
        }
        if let url = bundledURL(request.ownerID, request.kind), let image = cached(url) { return image }
        if let id = request.catalogID, let image = await catalogImage(id, request) { return image }
        // 没有剧照也没有视频可截时，把海报虚化了铺成背景。
        if request.kind == .backdrop, request.video == nil { return await blurredPoster(for: request, root: root) }
        guard let video = request.video else { return nil }
        // 片名会印在封面上，所以封面的缓存键要带上片名；后面的数字在改封面样式时加一。
        let titleKey = request.kind == .poster ? "|\(request.title)|\(request.year ?? 0)|3" : "|3"
        let url = generatedURL("video|\(video.fingerprint)|\(request.kind.rawValue)\(titleKey)")
        if let image = cached(url) { return image }
        guard let root else { return nil }

        if let task = running[url.path] { return await task.value }
        let previous = lastGeneration
        let task = Task { () -> CGImage? in
            await previous?.value
            return await generate(request, video: video, root: root, to: url)
        }
        running[url.path] = task
        lastGeneration = Task { _ = await task.value }
        let image = await task.value
        running[url.path] = nil
        return image
    }

    struct TitleLogo { var image: CGImage; var needsName: Bool }

    /// 片名艺术字。片单取来的官方艺术字多半是外文，要在旁边补中文名；用户自己放的不用。
    func titleLogo(for item: ShelfItem, root: URL?) async -> TitleLogo? {
        let request = ArtRequest.logo(item)
        guard let image = await image(for: request, root: root) else { return nil }
        let own = request.image != nil || [customURL(request.ownerID, .logo), bundledURL(request.ownerID, .logo)].contains { $0.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        return TitleLogo(image: image, needsName: !own && item.entry?.titleFont != "官方")
    }

    private func catalogImage(_ id: String, _ request: ArtRequest) async -> CGImage? {
        let url = paths.catalogArt.appendingPathComponent("\(Self.hash(id))-\(request.kind.rawValue).\(request.kind.fileExtension)")
        let key = URL(fileURLWithPath: url.path + (request.isCard ? "#card" : ""))
        if let image = memory.object(forKey: key.path as NSString) { return image }
        guard let image = await Self.decode(url, maxPixel: request.isCard ? 640 : request.kind.maxPixel, isLogo: request.kind == .logo) else { return nil }
        remember(image, key)
        return image
    }

    /// 不占着这个 actor，几张图可以同时解。
    private nonisolated static func decode(_ url: URL, maxPixel: Int, isLogo: Bool) async -> CGImage? {
        guard !Task.isCancelled, let image = downsample(url, maxPixel: maxPixel) else { return nil }
        return isLogo ? LogoArt.prepare(image) : image
    }

    private func blurredPoster(for request: ArtRequest, root: URL?) async -> CGImage? {
        var poster = request
        poster.kind = .poster
        poster.isCard = true
        let key = URL(fileURLWithPath: "/blur/" + Self.hash(request.ownerID))
        if let image = memory.object(forKey: key.path as NSString) { return image }
        guard let source = await image(for: poster, root: root), let image = Self.blurred(source) else { return nil }
        remember(image, key)
        return image
    }

    private static func blurred(_ image: CGImage) -> CGImage? {
        let size = CGSize(width: 960, height: 540), scale = size.width / CGFloat(image.width)
        let extent = CGRect(origin: .zero, size: size)
        let height = CGFloat(image.height) * scale
        let scaled = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            // 偏上取一段：人脸多在海报上半部。
            .transformed(by: CGAffineTransform(translationX: 0, y: -(height - size.height) * 0.62))
        let soft = scaled.clampedToExtent().applyingGaussianBlur(sigma: 38).cropped(to: extent)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(soft, from: extent)
    }

    private func generate(_ request: ArtRequest, video: MediaFile, root: URL, to url: URL) async -> CGImage? {
        let fractions = request.kind == .thumbnail ? [0.07, 0.12, 0.17, 0.22, 0.27, 0.32, 0.37, 0.42] : [0.12, 0.2, 0.28, 0.37, 0.46, 0.55, 0.64]
        // 封面和背景用同一帧，画面更统一。
        let frameURL = generatedURL("frame|\(video.fingerprint)|\(request.kind == .thumbnail ? "thumb" : "key")|3")
        var frame = cached(frameURL)
        if frame == nil, let picked = await FramePicker.pick(from: video.url(in: root), fractions: fractions, maxPixel: request.kind == .thumbnail ? 800 : 2560) {
            Self.write(picked, to: frameURL)
            frame = picked
        }
        guard let frame else { return nil }
        guard request.kind == .poster else {
            Self.write(frame, to: url)
            remember(frame, url)
            return frame
        }
        let focus = FramePicker.focusX(in: frame)
        guard let cover = await GeneratedCover.render(frame: frame, focusX: focus, title: request.title, year: request.year) else { return frame }
        Self.write(cover, to: url)
        remember(cover, url)
        return cover
    }

    // MARK: 用户自己的图片

    func saveCustom(_ data: Data, ownerID: String, kind: ArtKind) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = Self.downsample(source, maxPixel: kind.maxPixel) else { return false }
        let url = customURL(ownerID, kind)
        memory.removeObject(forKey: url.path as NSString)
        return Self.write(image, to: url)
    }

    func removeCustom(ownerID: String) {
        for kind in ArtKind.allCases {
            let url = customURL(ownerID, kind)
            memory.removeObject(forKey: url.path as NSString)
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: 文件

    private static func name(_ owner: String, _ kind: ArtKind) -> String { "\(hash(owner))-\(kind.rawValue).\(kind.fileExtension)" }
    private func customURL(_ owner: String, _ kind: ArtKind) -> URL { paths.customArt.appendingPathComponent(Self.name(owner, kind)) }
    private func bundledURL(_ owner: String, _ kind: ArtKind) -> URL? { paths.bundledArt?.appendingPathComponent(Self.name(owner, kind)) }
    private func generatedURL(_ key: String, _ kind: ArtKind = .poster) -> URL { paths.generatedArt.appendingPathComponent("\(Self.hash(key)).\(kind.fileExtension)") }
    private static func hash(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }

    private func cached(_ url: URL) -> CGImage? {
        if let image = memory.object(forKey: url.path as NSString) { return image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        remember(image, url)
        return image
    }

    private func remember(_ image: CGImage, _ url: URL) { memory.setObject(image, forKey: url.path as NSString, cost: image.bytesPerRow * image.height) }

    static func downsample(_ url: URL, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary).flatMap { downsample($0, maxPixel: maxPixel) }
    }

    static func downsample(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    @discardableResult
    static func write(_ image: CGImage, to url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, (url.pathExtension == "png" ? UTType.png : .jpeg).identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        return CGImageDestinationFinalize(dest) && data.write(to: url, atomically: true)
    }
}

extension ArtKind {
    var maxPixel: Int {
        switch self {
        case .poster: return 1500
        case .backdrop: return 2560
        case .thumbnail: return 800
        case .logo: return 1200
        case .portrait: return 720
        }
    }
}

/// 在几个时间点各取一帧，选亮度合适、有层次、有人物、画面里文字最少（避开压制字幕）的一张。全部在本机用系统框架计算。
enum FramePicker {
    static func pick(from url: URL, fractions: [Double], maxPixel: Int) async -> CGImage? {
        guard let media = try? MediaAsset(url: url), let duration = try? await media.asset.load(.duration).seconds, duration > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: media.asset)
        generator.appliesPreferredTrackTransform = true
        // 允许落到附近的关键帧，省去大量解码。
        generator.requestedTimeToleranceBefore = CMTime(seconds: 6, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 6, preferredTimescale: 600)
        generator.maximumSize = CGSize(width: 960, height: 960)

        var best: (score: Double, time: CMTime)?
        // 影片自带的上下黑边。暗场景会让黑边看起来更宽，所以取各帧里最窄的。
        var bar = 0.5
        for f in fractions {
            guard let (image, actual) = try? await generator.image(at: CMTime(seconds: duration * f, preferredTimescale: 600)) else { continue }
            bar = min(bar, blackBar(in: image))
            let s = score(image)
            if best == nil || s > best!.score { best = (s, actual) }
        }
        guard let best else { return nil }
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try? await generator.image(at: best.time).image
        withExtendedLifetime(media) {}
        guard let image, bar > 0.01, bar < 0.2 else { return image }
        let inset = (CGFloat(image.height) * bar).rounded(.up) + 1
        return image.cropping(to: CGRect(x: 0, y: inset, width: CGFloat(image.width), height: CGFloat(image.height) - inset * 2)) ?? image
    }

    private static func gray(_ image: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
        var px = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return px }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return px
    }

    /// 顶部黑边占画面高度的比例。只量顶部：底部黑边里可能压着字幕，而黑边总是上下对称的。
    private static func blackBar(in image: CGImage) -> Double {
        let w = 48, h = image.height
        let px = gray(image, w, h)
        let rows = (0..<h).prefix { y in px[y * w..<(y + 1) * w].allSatisfy { $0 < 12 } }.count
        return Double(rows) / Double(h)
    }

    private static func score(_ image: CGImage) -> Double {
        let values = gray(image, 64, 36).map { Double($0) / 255 }
        let mean = values.reduce(0, +) / Double(values.count)
        let deviation = (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()

        let faces = VNDetectFaceRectanglesRequest(), text = VNDetectTextRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([faces, text])
        let hasSubtitle = (text.results ?? []).contains { $0.boundingBox.midY < 0.3 && abs($0.boundingBox.midX - 0.5) < 0.25 }
        let textWidth = (text.results ?? []).map { Double($0.boundingBox.width) }.reduce(0, +)
        let face = (faces.results ?? []).map { Double($0.boundingBox.height) }.max() ?? 0
        return deviation * 2 - abs(mean - 0.36) * 1.4 - (hasSubtitle ? 1 : 0) - min(textWidth, 1) * 0.5 + (face > 0.1 ? 0.25 + min(face, 0.6) * 0.3 : 0)
    }

    /// 竖版裁切时应该对准的横向位置（0–1）：优先又大又清晰的脸（虚化的路人不算），其次视觉重心。
    static func focusX(in image: CGImage) -> CGFloat {
        let faces = VNDetectFaceCaptureQualityRequest(), saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        try? VNImageRequestHandler(cgImage: image).perform([faces, saliency])
        func weight(_ f: VNFaceObservation) -> CGFloat { f.boundingBox.width * f.boundingBox.height * pow(CGFloat(f.faceCaptureQuality ?? 0.1), 2) }
        if let face = faces.results?.max(by: { weight($0) < weight($1) }) { return face.boundingBox.midX }
        return saliency.results?.first?.salientObjects?.first?.boundingBox.midX ?? 0.5
    }
}

/// 没有现成海报时生成的封面：一帧画面加竖排片名。
struct GeneratedCover: View {
    static let size = CGSize(width: 800, height: 1200)
    let frame: CGImage
    let focusX: CGFloat
    let title: String
    let year: Int?

    @MainActor
    static func render(frame: CGImage, focusX: CGFloat, title: String, year: Int?) -> CGImage? {
        let renderer = ImageRenderer(content: GeneratedCover(frame: frame, focusX: focusX, title: title, year: year))
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.cgImage
    }

    private var cropped: CGImage {
        // 底部常有压制字幕，裁掉一截。
        let h = CGFloat(frame.height) * 0.88, w = min(CGFloat(frame.width), h * 2 / 3)
        let x = min(max(0, focusX * CGFloat(frame.width) - w / 2), CGFloat(frame.width) - w)
        return frame.cropping(to: CGRect(x: x, y: 0, width: w, height: h)) ?? frame
    }

    private var isCJK: Bool { title.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
    private var isVertical: Bool { isCJK && title.count <= 9 && !title.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic } }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Image(decorative: cropped, scale: 1).resizable().scaledToFill().frame(width: Self.size.width, height: Self.size.height).clipped()
            LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0), .init(color: .clear, location: 0.35), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
            if isVertical {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.5, y: 0.5))
                VStack(spacing: 2) {
                    ForEach(Array(title.enumerated()), id: \.offset) { _, c in
                        Text(c == "·" ? "・" : String(c)).font(.custom("STSongti-SC-Black", size: glyph)).frame(height: c == "·" ? glyph * 0.5 : glyph * 1.08)
                    }
                    if let year { Text(String(year)).font(.system(size: 34, weight: .medium)).tracking(2).opacity(0.8).padding(.top, 26) }
                }
                .padding(.leading, 56).padding(.bottom, 64)
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title).font(.custom("STSongti-SC-Black", size: title.count > 14 ? 76 : 96)).lineLimit(4).minimumScaleFactor(0.5)
                    if let year { Text(String(year)).font(.system(size: 34, weight: .medium)).tracking(2).opacity(0.8) }
                }
                .padding(56)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
    }

    private var glyph: CGFloat { title.count <= 5 ? 132 : title.count <= 7 ? 108 : 86 }
}
