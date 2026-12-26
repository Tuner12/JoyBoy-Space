import LocalCinemaCore
import SwiftUI

extension View {
    /// 详情页按钮的玻璃底：剧照亮的地方也看得清。
    func detailGlass<S: InsettableShape>(_ shape: S, hovering: Bool = false, pressed: Bool = false) -> some View {
        background { shape.fill(.ultraThinMaterial).overlay { shape.fill(.white.opacity(pressed ? 0.26 : hovering ? 0.18 : 0.04)) } }
            .overlay { shape.strokeBorder(.white.opacity(hovering ? 0.30 : 0.13), lineWidth: 1).allowsHitTesting(false) }
    }
}

/// 圆形玻璃按钮。点亮时变成白底黑字。
struct DetailCircleStyle: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, isOn: isOn) }
    private struct Inner: View {
        let configuration: Configuration
        let isOn: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false
        var body: some View {
            configuration.label
                .labelStyle(.iconOnly).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isOn ? DetailMetrics.ink : .white)
                .frame(width: DetailMetrics.control, height: DetailMetrics.control)
                .background { if isOn { Circle().fill(.white.opacity(hovering ? 1 : 0.92)) } }
                .detailGlass(Circle(), hovering: hovering, pressed: configuration.isPressed)
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.95 : hovering && enabled ? 1.06 : 1)
                .opacity(enabled ? 1 : 0.45)
                .animation(DetailMetrics.spring, value: hovering)
                .animation(DetailMetrics.spring, value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// 带字的玻璃按钮，宽度随内容。
struct DetailPillStyle: ButtonStyle {
    var height = DetailMetrics.control
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, height: height) }
    private struct Inner: View {
        let configuration: Configuration
        let height: CGFloat
        @State private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: height > 40 ? 15 : 13, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, height * 0.42).frame(height: height).fixedSize()
                .detailGlass(Capsule(), hovering: hovering, pressed: configuration.isPressed)
                .contentShape(Capsule())
                .animation(DetailMetrics.spring, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// 白色主按钮。看到一半时，字后面带一条细进度和剩余时间。
struct DetailPlayButton: View {
    let title: String
    var symbol = "play.fill"
    var progress: WatchProgress?
    let action: () -> Void

    private var resume: WatchProgress? { progress.flatMap { $0.isInProgress && $0.duration > 0 ? $0 : nil } }
    private var remaining: String? { resume.map { "剩 " + Format.duration($0.remaining) } }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .bold)).contentTransition(.symbolEffect(.replace))
                Text(title).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                if let resume, let remaining {
                    Capsule().fill(DetailMetrics.ink.opacity(0.16))
                        .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: max(4, 64 * resume.fraction)) }
                        .frame(width: 64, height: 4).padding(.leading, 4)
                    Text(remaining).font(.system(size: 13, weight: .medium)).foregroundStyle(DetailMetrics.ink.opacity(0.62))
                }
            }
        }
        .buttonStyle(Style())
        .keyboardShortcut(.defaultAction)
        .accessibilityLabel([title, remaining].compactMap { $0 }.joined(separator: "，"))
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration) }
        struct Inner: View {
            let configuration: Configuration
            @Environment(\.isEnabled) private var enabled
            @State private var hovering = false
            var body: some View {
                configuration.label
                    .foregroundStyle(DetailMetrics.ink)
                    .padding(.leading, 22).padding(.trailing, 26).frame(minWidth: 128).frame(height: DetailMetrics.control).fixedSize()
                    .background(.white.opacity(enabled ? (hovering ? 1 : 0.93) : 0.42), in: Capsule())
                    .contentShape(Capsule())
                    .scaleEffect(configuration.isPressed ? 0.97 : hovering && enabled ? 1.03 : 1)
                    .animation(DetailMetrics.spring, value: hovering)
                    .animation(DetailMetrics.spring, value: configuration.isPressed)
                    .onHover { hovering = $0 }
            }
        }
    }
}

/// 片库断开时，说明播放按钮为什么按不了。
struct DetailProblem: View {
    let problem: LibraryError
    var body: some View { Label(problem.title, systemImage: "externaldrive.badge.xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent) }
}

/// 细描边的小标签：分级、4K、HDR、5.1。
struct DetailTag: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.88))
            .padding(.horizontal, 6).frame(height: 19)
            .overlay { RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(.white.opacity(0.42), lineWidth: 1) }
            .fixedSize()
    }
}

/// 一行放不下时整组换到下一行，不会把某一组从中间截断。
struct DetailFlow: Layout {
    var spacing: CGFloat = 14
    var lineSpacing: CGFloat = 9

    private struct Line { var items: [(index: Int, x: CGFloat, size: CGSize)] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func lines(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var result: [Line] = [Line()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil))
            if size.width == 0 { continue }
            var x = result[result.count - 1].items.isEmpty ? 0 : result[result.count - 1].width + spacing
            if x > 0, x + size.width > width { result.append(Line()); x = 0 }
            result[result.count - 1].items.append((i, x, size))
            result[result.count - 1].width = x + size.width
            result[result.count - 1].height = max(result[result.count - 1].height, size.height)
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: lines.map(\.width).max() ?? 0, height: lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(lines.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(subviews, width: proposal.width ?? bounds.width) {
            for item in line.items { subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: y + line.height / 2), anchor: .leading, proposal: ProposedViewSize(item.size)) }
            y += line.height + lineSpacing
        }
    }
}

/// 简介先露三行，点一下展开，再点收起。
struct DetailOverview: View {
    let text: String
    @State private var expanded = false
    @State private var truncated = false

    private var words: some View { Text(text).font(.system(size: 15)).lineSpacing(5) }

    var body: some View {
        if truncated {
            Button { withAnimation(DetailMetrics.spring) { expanded.toggle() } } label: { block.contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(text)
        } else { block }
    }

    private var block: some View {
        Reveal(amount: expanded ? 1 : 0) {
            words.fixedSize(horizontal: false, vertical: true)
            words.lineLimit(3).hidden().accessibilityHidden(true)
        }
        .clipped()
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                // 最后一行的末尾淡出，让给“更多”。
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 56)
                    Color.clear.frame(width: 38)
                }
                .frame(height: truncated ? 20 : 0)
                .overlay { Rectangle().opacity(expanded ? 1 : 0) }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if truncated { Text("更多").font(.system(size: 14, weight: .semibold)).opacity(expanded ? 0 : 1).accessibilityHidden(true) }
        }
        .background {
            GeometryReader { g in
                words.fixedSize(horizontal: false, vertical: true).frame(width: g.size.width, alignment: .leading).hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full in if !expanded { truncated = full > g.size.height + 2 } }
            }
            .accessibilityHidden(true)
        }
    }

    /// 高度在三行和全文之间连续变化，文字本身不重排。
    private struct Reveal: Layout {
        var amount: CGFloat
        var animatableData: CGFloat { get { amount } set { amount = newValue } }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let ask = ProposedViewSize(width: proposal.width, height: nil)
            let full = subviews[0].sizeThatFits(ask), short = subviews[1].sizeThatFits(ask)
            return CGSize(width: full.width, height: short.height + (full.height - short.height) * amount)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil)) }
        }
    }
}

struct RatingsRow: View {
    let ratings: Ratings
    var body: some View {
        HStack(spacing: 14) {
            ForEach(ratings.entries, id: \.source) { entry in
                HStack(spacing: 5) {
                    // 星星就代表社区评分，其他评分才需要写来源。
                    if entry.source == "社区评分" { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.star) }
                    else { Text(entry.source).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.66)) }
                    Text(entry.score).font(.system(size: 14, weight: .bold)).monospacedDigit()
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(entry.source) \(entry.score)")
            }
        }
        .fixedSize()
    }
}

/// 点名字就搜这个人的其他作品。
struct PeopleLine: View {
    @EnvironmentObject private var model: AppModel
    let names: [String]
    var size: CGFloat = 13

    private var text: AttributedString {
        var line = AttributedString()
        for (i, name) in names.enumerated() {
            if i > 0 { line += AttributedString("  ·  ") }
            var part = AttributedString(name)
            part.link = URL(string: "joyboy:" + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
            part.foregroundColor = .white.opacity(0.85)
            line += part
        }
        return line
    }

    var body: some View {
        if !names.isEmpty {
            Text(text).font(.system(size: size, weight: .medium)).lineSpacing(4).foregroundStyle(.white.opacity(0.4)).tint(.white)
                .environment(\.openURL, OpenURLAction { url in
                    if let name = url.absoluteString.dropFirst("joyboy:".count).removingPercentEncoding { model.search(for: name) }
                    return .handled
                })
        }
    }
}

/// 想看、在看、看完，三选一，再点一次取消。没有片源时它就是主操作。
struct MarkPicker: View {
    @EnvironmentObject private var model: AppModel
    @Namespace private var space
    let item: ShelfItem

    var body: some View {
        let state = model.state(of: item)
        HStack(spacing: 0) {
            ForEach(WatchStatus.allCases, id: \.self) { s in
                let on = state.status == s
                Button { withAnimation(DetailMetrics.spring) { model.mark(s, item) } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: s.symbol).font(.system(size: 11, weight: .bold))
                        Text(s.rawValue).font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(on ? DetailMetrics.ink : .white.opacity(0.88))
                    .padding(.horizontal, 17).frame(height: DetailMetrics.control - 8)
                    .background { if on { Capsule().fill(.white.opacity(0.94)).matchedGeometryEffect(id: "选中", in: space) } }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4).detailGlass(Capsule()).fixedSize()
    }
}

/// 有片源时，想看、在看、看完收进一个圆形按钮。图标用书签，不和旁边的播放键混在一起。
struct MarkMenu: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem

    var body: some View {
        let state = model.state(of: item)
        let name = state.status.map { $0.rawValue + (state.episodes.map { " \($0.done)/\($0.total)" } ?? "") } ?? "标记"
        Menu {
            ForEach(WatchStatus.allCases, id: \.self) { s in
                Toggle(isOn: Binding(get: { state.status == s }, set: { _ in model.mark(s, item) })) { Label(state.status == s ? name : s.rawValue, systemImage: s.symbol) }
            }
        } label: { Label(name, systemImage: state.status == nil ? "bookmark" : state.status == .watched ? "checkmark" : "bookmark.fill") }
            .menuStyle(.button).buttonStyle(DetailCircleStyle(isOn: state.status == .watched)).menuIndicator(.hidden).fixedSize()
            .help(name).accessibilityLabel(name)
    }
}

struct FavoriteButton: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var body: some View {
        let name = item.isFavorite ? "取消收藏" : "收藏"
        Button { withAnimation(DetailMetrics.spring) { model.toggleFavorite(item) } } label: {
            Label { Text(name) } icon: {
                Image(systemName: item.isFavorite ? "heart.fill" : "heart").foregroundStyle(item.isFavorite ? Theme.accent : .white).contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(DetailCircleStyle()).help(name).accessibilityLabel(name)
    }
}

/// 不常用的操作都收在这里。
struct DetailMoreMenu<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    @ViewBuilder var content: Content

    var body: some View {
        Menu {
            content
            ArtworkMenu(ownerID: item.id)
            if !item.isPlayable {
                Divider()
                Button(model.root == nil ? "选择片库文件夹…" : "打开片库文件夹") { model.revealFolder(for: item) }
            }
        } label: { Label("更多", systemImage: "ellipsis") }
            .menuStyle(.button).buttonStyle(DetailCircleStyle()).menuIndicator(.hidden).fixedSize()
            .help("更多").accessibilityLabel("更多")
    }
}
