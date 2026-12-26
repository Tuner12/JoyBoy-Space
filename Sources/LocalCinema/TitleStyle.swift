import AppKit
import LocalCinemaCore
import SwiftUI

/// 没有官方片名艺术字时，片名用什么字体。片单里写了就按片单，没写就按类型挑。
struct TitleStyle: Hashable {
    var fontName: String
    var scale: CGFloat
    var color: Color = .white

    func font(_ size: CGFloat) -> Font { .custom(fontName, size: size * scale) }

    /// 片单里可以写的字体名。都是 macOS 自带的，后面的数让各种字体看上去一样大。
    private static let faces: [String: (String, CGFloat)] = [
        "宋体": ("STSongti-SC-Black", 1), "黑体": ("FZLTTHK--GBK1-0", 0.98), "楷体": ("STKaitiSC-Black", 1.08), "行楷": ("STXingkaiSC-Bold", 1.16),
        "隶书": ("STBaoliSC-Regular", 1.08), "细隶": ("STLibianSC-Regular", 1.14), "魏碑": ("WeibeiSC-Bold", 1.12), "圆体": ("STYuanti-SC-Bold", 0.98),
        "娃娃体": ("DFWaWaSC-W5", 1.1), "手札体": ("HannotateSC-W7", 1.02), "翩翩体": ("HanziPenSC-W5", 1.06), "凌慧体": ("MLingWaiMedium-SC", 1.42),
        "雅痞": ("YuppySC-Regular", 1.02), "仿宋": ("STFangsong", 1.06),
    ]
    private static let latin: [(words: [String], font: String, scale: CGFloat)] = [
        (["电子"], "Futura-Bold", 0.86), (["说唱", "嘻哈"], "AvenirNextCondensed-Heavy", 1.06), (["民谣", "乡村"], "AmericanTypewriter-Bold", 0.92),
        (["金属", "朋克", "摇滚", "另类"], "HelveticaNeue-CondensedBlack", 1.04), (["原声", "古典", "音乐剧"], "Baskerville-Bold", 1.02), (["爵士", "灵魂"], "Didot-Bold", 0.96),
    ]
    private static let chinese: [(words: [String], face: String)] = [
        (["武侠", "仙侠", "古装", "历史", "神话", "宫廷"], "隶书"), (["科幻", "犯罪", "动作", "警匪", "悬疑", "惊悚", "恐怖", "战争", "说唱", "摇滚", "朋克", "金属", "热血"], "黑体"),
        (["日常", "校园", "搞笑", "治愈", "儿童"], "圆体"), (["爱情", "青春", "恋爱"], "楷体"), (["民谣", "喜剧", "家庭", "生活", "美食"], "手札体"),
    ]

    static func pick(for item: ShelfItem) -> TitleStyle {
        let color = item.entry?.titleColor.flatMap(Color.init(hex:)) ?? .white
        if let name = item.entry?.titleFont, let style = face(name, color) { return style }
        let genres = (item.entry?.genres ?? []).joined(separator: " ")
        func hit(_ words: [String]) -> Bool { words.contains { genres.contains($0) } }
        if !item.title.hasHan, item.category == .music {
            let found = latin.first { hit($0.words) }
            return TitleStyle(fontName: found?.font ?? "AvenirNext-Heavy", scale: found?.scale ?? 0.9, color: color)
        }
        return chinese.first { hit($0.words) }.flatMap { face($0.face, color) } ?? face(item.category == .anime ? "圆体" : "宋体", color) ?? TitleStyle(fontName: "PingFangSC-Semibold", scale: 1, color: color)
    }

    /// 这台 Mac 上没装的字体退回宋体。
    private static func face(_ name: String, _ color: Color) -> TitleStyle? {
        guard let (font, scale) = faces[name], NSFont(name: font, size: 12) != nil else { return name == "宋体" ? nil : face("宋体", color) }
        return TitleStyle(fontName: font, scale: scale, color: color)
    }
}

extension String {
    var hasHan: Bool { unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
}

extension Color {
    /// “#E8462E”这样的写法。
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double(v >> 16) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// 片名。有官方艺术字就用艺术字，上面不是中文时在下面补一行中文名；没有就用配好的字体写。
struct TitleArt: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var size: CGFloat = 66
    @State private var logo: ArtworkService.TitleLogo?
    @State private var checked = false

    private func fitted(_ image: CGImage) -> CGSize {
        // 扁的和方的艺术字按面积放，看上去一样重。
        let k = size / 66, ratio = CGFloat(image.width) / CGFloat(max(1, image.height))
        var height = min(112 * k, (46_000 * k * k / ratio).squareRoot())
        height = min(height, 460 * k / ratio)
        return CGSize(width: height * ratio, height: height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let logo {
                let box = fitted(logo.image)
                Image(decorative: logo.image, scale: 1).resizable().interpolation(.high).frame(width: box.width, height: box.height)
                    .accessibilityElement().accessibilityLabel(item.title)
                if logo.needsName, item.title.hasHan { Text(item.title).font(.system(size: size > 60 ? 22 : 19, weight: .bold)).accessibilityHidden(true) }
            } else {
                let style = TitleStyle.pick(for: item)
                Text(item.title).font(style.font(item.title.count > 10 ? size * 0.73 : size)).foregroundStyle(style.color).lineLimit(2).minimumScaleFactor(0.6)
                    .frame(maxWidth: 860 * max(1, size / 66), alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .opacity(checked ? 1 : 0)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 12)
        .task(id: model.artRevision) {
            logo = await model.artwork.titleLogo(for: item, root: model.availableRoot)
            checked = true
        }
    }
}
