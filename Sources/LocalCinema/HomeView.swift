import LocalCinemaCore
import SwiftUI

/// 首页：剧照铺满窗口，左下是当前这部的片名，底部一排排海报可以左右滑。鼠标停在哪张海报上，上面就换成哪一部。
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    /// 滑下去以后顶栏要垫一层底，不然标签会和海报叠在一起。
    @Binding var raised: Bool
    @State private var tint = Theme.base
    @State private var focusedID: String?
    @State private var pendingFocus: Task<Void, Never>?
    @State private var scroll = ScrollOffset()

    var body: some View {
        let continued = model.continueItems
        let hero = focusedID.flatMap(model.item) ?? continued.first.flatMap(shelfItem) ?? model.picks.first
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 46) {
                    HeroText(item: hero, resume: continued.first { shelfItem($0)?.id == hero?.id })
                        .frame(height: max(330, g.size.height - 372), alignment: .bottomLeading)
                        .padding(.horizontal, Theme.margin)
                        .padding(.bottom, -14)
                    // 第一排永远是海报；正在看的那部已经在上面的大图里，“继续观看”排在后面。
                    let rails = rails
                    ForEach(rails.prefix(1), id: \.title, content: row)
                    if !continued.isEmpty { continueRow(continued) }
                    let wanted = model.shelf.filter { $0.category != .music && model.state(of: $0).status == .want }
                    if !wanted.isEmpty { Rail(title: "想看", items: wanted, onFocus: focus) }
                    ForEach(rails.dropFirst(), id: \.title, content: row)
                }
                .frame(width: g.size.width, alignment: .leading)
                .padding(.bottom, 110)
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { scroll.y = $0; raised = $0 > 40 }
            }
            .scrollIndicators(.never)
            .background { ambient(hero, size: g.size) }
            .overlay(alignment: .topLeading) { status.padding(.horizontal, Theme.margin).padding(.top, 84) }
            .overlay { if model.shelf.isEmpty, model.problem == nil, !model.isScanning { empty } }
        }
        .ignoresSafeArea()
        .onChange(of: model.player == nil) { focusedID = nil }
    }

    private func row(_ rail: RailContent) -> some View {
        Rail(title: rail.title, items: rail.items, onFocus: focus, onTitle: rail.tab.map { tab in { model.show(tab) } })
    }

    private func shelfItem(_ c: ContinueItem) -> ShelfItem? {
        switch c.content {
        case .movie(let m): return model.item(m.id)
        case .episode(let s, _): return model.item(s.id)
        }
    }

    /// 快速划过一排海报时不跟着闪，停住一小会儿才换。
    private func focus(_ item: ShelfItem?) {
        pendingFocus?.cancel()
        guard let item, item.id != focusedID else { return }
        pendingFocus = Task {
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled { withAnimation(.easeInOut(duration: 0.5)) { focusedID = item.id } }
        }
    }

    // MARK: 每一排

    private struct RailContent {
        var title: String
        var items: [ShelfItem]
        var tab: AppModel.Tab?
    }

    private var rails: [RailContent] {
        var result: [RailContent] = []
        if !model.picks.isEmpty { result.append(RailContent(title: model.picks.contains(where: \.isFavorite) ? "我的收藏" : "片库", items: model.picks)) }
        let shown = Set(model.picks.map(\.id))
        func add(_ title: String, _ items: [ShelfItem], _ tab: AppModel.Tab) {
            // 和第一排完全重复的就不用再出一排。
            if !items.allSatisfy({ shown.contains($0.id) }) { result.append(RailContent(title: title, items: items, tab: tab)) }
        }
        for group in model.groups(in: .movie) { add(group.title, group.items, .wall(.movie)) }
        for category in [LocalCinemaCore.Category.series, .anime, .music] { add(category.rawValue, model.shelf.filter { $0.category == category }, .wall(category)) }
        return result
    }

    private func continueRow(_ items: [ContinueItem]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("继续观看").font(.system(size: 22, weight: .bold)).padding(.horizontal, Theme.margin)
            ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: 22) { ForEach(items) { ContinueCard(item: $0) } } }
                .contentMargins(.horizontal, Theme.margin, for: .scrollContent).scrollIndicators(.never).scrollClipDisabled()
        }
    }

    // MARK: 背景

    private func ambient(_ hero: ShelfItem?, size: CGSize) -> some View {
        ZStack {
            tint
            if let hero {
                Artwork(request: .backdrop(hero)) { image in withAnimation(.easeInOut(duration: 0.6)) { tint = Theme.tint(from: image) } }
                    .id(hero.id)
                    .transition(.opacity)
                    .overlay { LinearGradient(stops: [.init(color: tint.opacity(0.25), location: 0), .init(color: tint.opacity(0.08), location: 0.3), .init(color: tint.opacity(0.9), location: 0.72), .init(color: tint, location: 1)], startPoint: .top, endPoint: .bottom) }
                    .overlay { LinearGradient(colors: [tint.opacity(0.75), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.62, y: 0.4)) }
                    .overlay { ScrollDim(scroll: scroll, tint: tint) }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .ignoresSafeArea()
    }

    // MARK: 状态

    @ViewBuilder private var status: some View {
        if let problem = model.problem { ProblemBanner(problem: problem) }
        else if model.isScanSlow { Text("正在读取片库…").font(.system(size: 14)).foregroundStyle(.white.opacity(0.8)) }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("片库是空的").font(Theme.display(40))
            Button("更换文件夹…") { model.chooseLibraryFolder() }.buttonStyle(GlassButtonStyle()).frame(width: 200)
        }
        .padding(Theme.margin).padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// 滑动距离单独放，滑的时候只有压暗的那一层跟着重画，海报不用动。
@Observable final class ScrollOffset { var y: CGFloat = 0 }

private struct ScrollDim: View {
    let scroll: ScrollOffset
    let tint: Color
    var body: some View { tint.opacity(min(0.92, max(0, scroll.y / 420))) }
}

/// 首页左下的片名、一行资料、两行简介和按钮。
private struct HeroText: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem?
    let resume: ContinueItem?

    /// 正在看的那一集和剩余时间。
    private var resumeText: String? {
        guard let resume else { return nil }
        var parts: [String] = []
        if case .episode(let s, let e) = resume.content { parts.append(PlayItem.episode(s, e).subtitle ?? "") }
        if resume.isNextUp { parts.append("下一集") } else if let p = model.progress[resume.id] { parts.append("剩 \(Format.duration(p.remaining))") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if let item { content(item).id(item.id).transition(.opacity) }
        }
    }

    private func content(_ item: ShelfItem) -> some View {
        let notes = model.notes(for: item)
        let facts = [item.year.map(String.init), item.category == .music ? item.artist : item.entry?.makers.prefix(2).joined(separator: "、").nilIfEmpty, notes.genres?.nilIfEmpty, notes.ratings?.imdb.map { "IMDb " + Ratings.outOfTen($0) }]
        return VStack(alignment: .leading, spacing: 14) {
            TitleArt(item: item, size: 54)
            Text(facts.compactMap { $0 }.joined(separator: "  |  ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            if let overview = notes.overview?.nilIfEmpty { Text(overview).font(.system(size: 15)).lineSpacing(5).lineLimit(2).frame(maxWidth: 640, alignment: .leading) }
            if let resumeText {
                HStack(spacing: 14) {
                    if let p = resume.flatMap({ model.progress[$0.id] }), p.isInProgress { ProgressBar(fraction: p.fraction, height: 4).frame(width: 150) }
                    Text(resumeText).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
            }
            HStack(spacing: 12) {
                if let play = model.playItem(for: item) {
                    Button { model.play(play) } label: { Label(model.progress[play.id]?.isInProgress == true ? "继续播放" : "播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle(height: 42)).frame(width: 150)
                } else if case .album = item.content {
                    Button { model.playMusic(item) } label: { Label("播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle(height: 42)).frame(width: 150)
                }
                Button("详情") { model.open(item.id) }.buttonStyle(GlassButtonStyle()).frame(width: 96)
            }
            .padding(.top, 4)
        }
        .shadow(color: .black.opacity(0.35), radius: 8)
    }
}

/// 一排可以左右滑的海报。触控板直接滑，鼠标用右上角的箭头翻。
struct Rail: View {
    let title: String
    let items: [ShelfItem]
    var onFocus: ((ShelfItem?) -> Void)?
    var onTitle: (() -> Void)?

    @State private var position: String?
    @State private var width: CGFloat = 0
    private let spacing: CGFloat = 20
    private var cardWidth: CGFloat { 162 }

    private var perPage: Int { max(1, Int((width - Theme.margin * 2 + spacing) / (cardWidth + spacing))) }
    private var first: Int { position.flatMap { id in items.firstIndex { $0.id == id } } ?? 0 }
    private var lastStart: Int { max(0, items.count - perPage) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                if let onTitle {
                    Button(action: onTitle) {
                        HStack(spacing: 7) {
                            Text(title).font(.system(size: 22, weight: .bold))
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("查看全部\(title)")
                } else { Text(title).font(.system(size: 22, weight: .bold)) }
                Spacer()
                if items.count > perPage {
                    arrow("chevron.left", "向左翻", enabled: first > 0) { turn(-1) }
                    arrow("chevron.right", "向右翻", enabled: first < lastStart) { turn(1) }
                }
            }
            .padding(.horizontal, Theme.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(items) { item in
                        PosterCard(item: item)
                            .frame(width: cardWidth)
                            .onHover { onFocus?($0 ? item : nil) }
                            // 滑到边上的海报慢慢变小变淡。
                            .scrollTransition(.interactive, axis: .horizontal) { card, phase in
                                card.opacity(1 - abs(phase.value) * 0.55).scaleEffect(1 - abs(phase.value) * 0.08)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
            .scrollPosition(id: $position, anchor: .leading)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.never)
            .scrollClipDisabled()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func turn(_ direction: Int) {
        let target = min(lastStart, max(0, first + direction * perPage))
        withAnimation(.spring(duration: 0.7, bounce: 0)) { position = items[target].id }
    }

    private func arrow(_ symbol: String, _ name: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32).background(.white.opacity(0.13), in: Circle()).contentShape(Circle()) }
            .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).help(name).accessibilityLabel(name)
    }
}

struct ContinueCard: View {
    @EnvironmentObject private var model: AppModel
    let item: ContinueItem

    private var playItem: PlayItem {
        switch item.content {
        case .movie(let m): return .movie(m)
        case .episode(let s, let e): return .episode(s, e)
        }
    }
    private var art: ArtRequest {
        switch item.content {
        case .movie(let m): return .backdrop(m)
        case .episode(_, let e): return .thumbnail(e)
        }
    }
    private var status: String {
        let p = model.progress[item.id]
        let time = item.isNextUp ? "下一集" : p.map { "剩 \(Format.duration($0.remaining))" }
        return [playItem.subtitle, time].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        Button { model.play(playItem) } label: {
            VStack(alignment: .leading, spacing: 12) {
                Artwork(request: art)
                    .frame(width: 368, height: 207)
                    .overlay(alignment: .bottom) {
                        if let p = model.progress[item.id], p.isInProgress {
                            ProgressBar(fraction: p.fraction, height: 5).padding(14)
                                .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 70) }
                        }
                    }
                    .overlay { PlayGlyph() }
                    .modifier(CardFrame())
                VStack(alignment: .leading, spacing: 4) {
                    Text(playItem.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(status).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                .frame(width: 368, alignment: .leading)
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("继续播放 \(playItem.title) \(status)")
        .contextMenu {
            Button("从头播放") { model.play(playItem, fromStart: true) }
            Button("标为已看完") { model.setWatched(true, id: item.id, duration: model.duration(of: playItem.file, id: item.id)) }
            Button("打开详情") {
                switch item.content {
                case .movie(let m): model.open(m.id)
                case .episode(let s, _): model.open(s.id)
                }
            }
        }
    }
}

struct PlayGlyph: View {
    @Environment(\.cardHovering) private var hovering
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: 20)).offset(x: 1.5).foregroundStyle(Color(white: 0.08))
            .frame(width: 56, height: 56).background(.white.opacity(0.95), in: Circle())
            .opacity(hovering ? 1 : 0).scaleEffect(hovering ? 1 : 0.85)
            .animation(.easeOut(duration: 0.18), value: hovering)
    }
}

/// 海报墙上的一张。影视是竖的，专辑是方的；右下角有播放标记的，硬盘上已经有文件。
struct PosterCard: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    @State private var dropTargeted = false

    private var detail: String {
        if item.category == .music { return item.artist ?? "" }
        if case .series(let s) = item.content { return [s.year.map(String.init), s.seasons.count > 1 ? "\(s.seasons.count) 季" : nil, "\(s.allEpisodes.count) 集"].compactMap { $0 }.joined(separator: " · ") }
        if case .movie(let m) = item.content, let edition = m.edition { return [m.year.map(String.init), edition].compactMap { $0 }.joined(separator: " · ") }
        return [item.year.map(String.init), item.entry?.makers.first].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        let state = model.state(of: item), fraction = state.fraction
        Button { model.open(item.id) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Artwork(request: .card(item))
                    .aspectRatio(item.category == .music ? 1 : 2 / 3, contentMode: .fit)
                    .overlay(alignment: .bottom) { if let fraction { ProgressBar(fraction: fraction).padding(10) } }
                    .overlay(alignment: .topTrailing) { StatusBadge(state: state).padding(8) }
                    .overlay(alignment: .bottomTrailing) { if item.isPlayable, fraction == nil { PlayableBadge().padding(9) } }
                    .modifier(CardFrame(dropTargeted: dropTargeted))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel([item.title, detail, state.status?.rawValue ?? "", item.isPlayable ? "可以播放" : ""].filter { !$0.isEmpty }.joined(separator: "，"))
        .onDrop(of: ImageDrop.types, isTargeted: $dropTargeted) { providers in
            ImageDrop.load(providers) { model.setArtwork($0, ownerID: item.id, kind: .poster) }
        }
        .contextMenu {
            Button(item.isFavorite ? "取消收藏" : "收藏") { model.toggleFavorite(item) }
            if item.category != .music {
                Divider()
                ForEach(WatchStatus.allCases, id: \.self) { s in
                    Toggle(s.rawValue, isOn: Binding(get: { model.state(of: item).status == s }, set: { _ in model.mark(s, item) }))
                }
            }
            Divider()
            ArtworkMenu(ownerID: item.id)
        }
    }
}

/// 海报右上角：想看、在看（剧集带集数）、看完。
struct StatusBadge: View {
    let state: WatchState
    var body: some View {
        if let status = state.status {
            HStack(spacing: 4) {
                Image(systemName: status.symbol).font(.system(size: 10, weight: .bold))
                Text(status.rawValue + (state.episodes.map { " \($0.done)/\($0.total)" } ?? "")).font(.system(size: 11, weight: .semibold)).monospacedDigit()
            }
            .foregroundStyle(status == .watched ? Color(white: 0.08) : .white)
            .padding(.horizontal, 8).frame(height: 22)
            .background(status == .watched ? AnyShapeStyle(.white.opacity(0.94)) : status == .watching ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.black.opacity(0.72)), in: Capsule())
            .shadow(color: .black.opacity(0.35), radius: 5)
        }
    }
}

extension WatchStatus {
    var symbol: String {
        switch self {
        case .want: return "bookmark.fill"
        case .watching: return "play.fill"
        case .watched: return "checkmark"
        }
    }
}

struct PlayableBadge: View {
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: 11)).offset(x: 1).foregroundStyle(Color(white: 0.08))
            .frame(width: 28, height: 28).background(.white, in: Circle()).shadow(color: .black.opacity(0.4), radius: 6)
    }
}
