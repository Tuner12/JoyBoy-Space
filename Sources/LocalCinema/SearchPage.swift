import LocalCinemaCore
import SwiftUI

/// 搜索结果。明显在找某一部时，那部铺在最上面；按人名找到时，上面写这个人的名字。
struct SearchPage: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var typed: TypedQuery
    @Binding var raised: Bool
    /// 正在显示的结果。打字时等新结果准备好才换，中间不会空一下。
    @State private var shown: Result?

    private struct Key: Equatable { var query: String; var shelf: [ShelfItem] }
    /// 一次搜索要显示的全部内容，搜完时算好。
    private struct Result {
        var outcome: SearchOutcome
        /// 除了最佳匹配以外的结果。
        var blocks: [PosterBlock] = []
        /// 剩下的太少时，和相关的作品连成一排，不孤零零地摆着。
        var more: [ShelfItem] = []
        /// 什么都没找到时摆一排收藏。
        var favorites: [ShelfItem] = []
        var isEmpty: Bool { outcome.items.isEmpty }
        var lead: ShelfItem? { outcome.best ?? outcome.items.first ?? favorites.first }
        /// 上面铺谁的剧照。结果很杂、说不准在找什么时不铺。
        var still: ShelfItem? { outcome.best ?? (outcome.person == nil ? nil : outcome.items.first) }
        var title: String? { outcome.person ?? (isEmpty ? "没有找到" : nil) }

        @MainActor init(_ outcome: SearchOutcome, model: AppModel) {
            self.outcome = outcome
            let sections = outcome.sections
            if let best = outcome.best, outcome.items.count <= 4, sections.count <= 1 {
                let rest = sections.first?.items ?? [], known = Set(rest.map(\.id))
                more = rest + Shelf.related(to: best, in: model.shelf).filter { !known.contains($0.id) }
            }
            if more.isEmpty { blocks = sections.map { PosterBlock(title: sections.count > 1 ? $0.category.rawValue : nil, items: $0.items) } }
            if outcome.items.isEmpty {
                let liked = model.picks.filter(\.isFavorite)
                favorites = liked.isEmpty ? model.picks : liked
            }
        }
    }

    var body: some View {
        ScrollViewReader { reader in
            BrowsePage(lead: shown?.lead, raised: $raised) { size, tint in
                if let shown {
                    page(shown, size: size)
                        .background(alignment: .top) { if let still = shown.still { StillBackdrop(item: still, tint: tint, size: size, height: banner(shown, size)) } }
                        .id("顶")
                }
            }
            .onChange(of: shown?.outcome.items.first?.id) { reader.scrollTo("顶", anchor: .top) }
        }
        .task(id: Key(query: typed.text, shelf: model.shelf)) { await update() }
    }

    private func update() async {
        let outcome = await model.find(typed.text)
        guard !Task.isCancelled, outcome != shown?.outcome else { return }
        let next = Result(outcome, model: model)
        if shown != nil {
            // 多打一个字可能暂时什么都没有，等一等再换成“没有找到”。
            if next.isEmpty { try? await Task.sleep(for: .milliseconds(350)) } else if let still = next.still { await prepare(still) }
            if Task.isCancelled { return }
        }
        typed.hasResults = !next.isEmpty
        withAnimation(shown == nil ? nil : .spring(duration: 0.4, bounce: 0)) { shown = next }
    }

    /// 先把大图读好再换页面，最多等四分之一秒。
    private func prepare(_ item: ShelfItem) async {
        final class Flag { var done = false }
        let flag = Flag(), artwork = model.artwork, root = model.availableRoot
        Task { @MainActor in
            _ = await artwork.image(for: .backdrop(item), root: root)
            _ = await artwork.titleLogo(for: item, root: root)
            flag.done = true
        }
        for _ in 0..<16 where !flag.done && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(16)) }
    }

    /// 剧照占多高：下面正好露出一排海报。
    private func banner(_ result: Result, _ size: CGSize) -> CGFloat {
        if result.outcome.best == nil { return max(250, size.height * 0.4) }
        return max(340, result.more.isEmpty ? size.height * 0.56 : size.height - 372)
    }

    private func page(_ result: Result, size: CGSize) -> some View {
        let banner = result.still == nil ? nil : banner(result, size), width = size.width - Theme.margin * 2
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                if let best = result.outcome.best { Headline(item: best).id(best.id).transition(.opacity) }
                else if let title = result.title { Text(title).font(Theme.display(banner == nil ? 38 : 54)).lineLimit(1).minimumScaleFactor(0.6).shadow(color: .black.opacity(0.5), radius: 12).id(title).transition(.opacity) }
            }
            .frame(height: banner ?? (result.title == nil ? 78 : 128))
            .padding(.horizontal, Theme.margin).padding(.bottom, banner != nil ? 34 : result.title == nil ? 10 : 30)
            if let best = result.outcome.best, !result.more.isEmpty {
                Rail(title: "更多", items: result.more).id(best.id).transition(.opacity)
            } else {
                PosterWall(blocks: result.isEmpty ? favorites(result.favorites, width) : result.blocks, width: width, viewport: size.height, room: result.isEmpty ? .infinity : size.height - (banner.map { $0 + 60 } ?? 120))
                    .padding(.horizontal, Theme.margin).transition(.opacity)
            }
        }
    }

    /// 正好排满一行的大海报。
    private func favorites(_ items: [ShelfItem], _ width: CGFloat) -> [PosterBlock] {
        guard let first = items.first else { return [] }
        let count = Int(((width + PosterLayout.gap) / (PosterLayout.largest + PosterLayout.gap)).rounded(.up))
        return [PosterBlock(title: first.isFavorite ? "我的收藏" : "片库", items: Array(items.prefix(count)))]
    }
}

/// 铺在页面上部的剧照，往下渐渐变成底色。
struct StillBackdrop: View {
    let item: ShelfItem
    let tint: Color
    let size: CGSize
    let height: CGFloat
    /// 只当底纹时压暗多少。
    var dim = 0.0

    var body: some View {
        let full = max(height + 60, size.width * 9 / 16), end = min(1, (height + 40) / full)
        ZStack { Artwork(request: .backdrop(item)).id(item.id).transition(.opacity) }
            .frame(width: size.width, height: full)
            .overlay {
                LinearGradient(stops: [.init(color: tint.opacity(0.2), location: 0), .init(color: tint.opacity(0.1), location: end * 0.35), .init(color: tint.opacity(0.82), location: end * 0.82), .init(color: tint, location: end)], startPoint: .top, endPoint: .bottom)
            }
            .overlay { tint.opacity(dim) }
            // 顶栏的字压在亮画面上也要看得清
            .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom).frame(height: 130) }
            .overlay { LinearGradient(colors: [tint.opacity(0.7), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.6, y: 0.4)) }
            .accessibilityHidden(true)
    }
}

/// 最佳匹配：片名、年份和导演，播放和详情。
private struct Headline: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem

    var body: some View {
        let makers = item.category == .music ? item.artist : item.entry?.makers.prefix(2).joined(separator: "、").nilIfEmpty
        HStack(alignment: .bottom, spacing: 28) {
            // 专辑没有剧照，后面只是一片虚化的颜色，封面要单独摆出来。
            if item.category == .music { Artwork(request: .card(item)).frame(width: 196, height: 196).modifier(CardFrame()) }
            VStack(alignment: .leading, spacing: 16) {
                TitleArt(item: item, size: 60)
                Text([item.year.map(String.init), makers].compactMap { $0 }.joined(separator: "  |  ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                HStack(spacing: 12) {
                    if let play = model.playItem(for: item) {
                        Button { start { model.play(play) } } label: { Label(model.progress[play.id]?.isInProgress == true ? "继续播放" : "播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle(height: 42)).frame(width: 150).disabled(model.problem != nil)
                    } else if case .album = item.content {
                        Button { start { model.playMusic(item) } } label: { Label("播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle(height: 42)).frame(width: 150).disabled(model.problem != nil)
                    }
                    Button("详情") { model.open(item.id) }.buttonStyle(GlassButtonStyle()).frame(width: 96)
                }
                .padding(.top, 4)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 8)
    }

    /// 直接播放也算这次搜索用上了。
    private func start(_ play: () -> Void) {
        BrowseStore.shared.remember(model.typed)
        play()
    }
}
