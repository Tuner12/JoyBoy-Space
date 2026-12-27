import LocalCinemaCore
import SwiftUI

/// 首页：剧照铺满窗口，左下是当前这部的片名，底部一排排海报可以左右滑。鼠标停在哪张海报上，上面就换成哪一部。
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    /// 滑下去以后顶栏要垫一层底，不然标签会和海报叠在一起。
    @Binding var raised: Bool
    @State private var hero = HeroStage()
    @State private var scroll = ScrollOffset()

    var body: some View {
        let continued = model.continueItems
        let first = continued.first.flatMap { model.item($0.ownerID) } ?? model.picks.first
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 46) {
                    HeroPanel(hero: hero, continued: continued)
                        .frame(height: max(330, g.size.height - 372), alignment: .bottomLeading)
                        .padding(.horizontal, Theme.margin)
                        .padding(.bottom, -6)
                    // 第一排永远是海报；正在看的那部已经在上面的大图里，“继续观看”排在后面。
                    let rails = rails
                    ForEach(rails.prefix(1), id: \.title) { row($0, isLead: true) }
                    if !continued.isEmpty { ContinueRow(items: continued).transition(.opacity) }
                    let wanted = model.shelf.filter { $0.category != .music && model.state(of: $0).status == .want }
                    if !wanted.isEmpty { Rail(title: "想看", items: wanted).equatable() }
                    ForEach(rails.dropFirst(), id: \.title) { row($0) }
                }
                .frame(width: g.size.width, alignment: .leading)
                .padding(.bottom, 110)
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { scroll.y = $0; raised = $0 > 40 }
            }
            .scrollIndicators(.never)
            .background { Ambient(hero: hero, scroll: scroll).frame(width: g.size.width, height: g.size.height).clipped().ignoresSafeArea() }
            .overlay(alignment: .topLeading) { status.padding(.horizontal, Theme.margin).padding(.top, 84) }
            .overlay { if model.shelf.isEmpty, model.problem == nil, !model.isScanning { empty } }
        }
        .ignoresSafeArea()
        .environment(\.heroStage, hero)
        .environment(\.posterScope, .home)
        .onChange(of: first?.id, initial: true) { hero.rest(on: first, in: model) }
        .onChange(of: model.artRevision) { hero.reload(in: model) }
        .onChange(of: model.problem == nil) { hero.reload(in: model) }
    }

    private func row(_ rail: RailContent, isLead: Bool = false) -> some View {
        Rail(title: rail.title, items: rail.items, onTitle: rail.tab.map { tab in { model.show(tab, group: rail.group) } }, isLead: isLead).equatable()
    }

    // MARK: 每一排

    private struct RailContent {
        var title: String
        var items: [ShelfItem]
        var tab: AppModel.Tab?
        var group: String?
    }

    private var rails: [RailContent] {
        var result: [RailContent] = []
        if !model.picks.isEmpty { result.append(RailContent(title: model.picks.contains(where: \.isFavorite) ? "我的收藏" : "片库", items: model.picks)) }
        let shown = Set(model.picks.map(\.id))
        func add(_ title: String, _ items: [ShelfItem], _ tab: AppModel.Tab, group: String? = nil) {
            // 和第一排完全重复的就不用再出一排。
            if !items.allSatisfy({ shown.contains($0.id) }) { result.append(RailContent(title: title, items: items, tab: tab, group: group)) }
        }
        for group in model.groups(in: .movie) { add(group.title, group.items, .wall(.movie), group: group.title) }
        for category in [LocalCinemaCore.Category.series, .anime, .music] { add(category.rawValue, model.shelf.filter { $0.category == category }, .wall(category)) }
        return result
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

/// 铺满窗口的剧照和压在上面的渐变。
private struct Ambient: View {
    let hero: HeroStage
    let scroll: ScrollOffset

    var body: some View {
        let tint = hero.tint
        ZStack {
            tint
            HeroBackdrop(picture: hero.picture)
            LinearGradient(stops: [.init(color: tint.opacity(0.25), location: 0), .init(color: tint.opacity(0.08), location: 0.3), .init(color: tint.opacity(0.9), location: 0.72), .init(color: tint, location: 1)], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [tint.opacity(0.75), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.62, y: 0.4))
            ScrollDim(scroll: scroll, tint: tint)
        }
        .allowsHitTesting(false)
    }
}

/// 滑动距离单独放，滑的时候只有压暗的那一层跟着重画，海报不用动。
@Observable final class ScrollOffset { var y: CGFloat = 0 }

private struct ScrollDim: View {
    let scroll: ScrollOffset
    let tint: Color
    var body: some View { tint.opacity(min(0.92, max(0, scroll.y / 420))) }
}

/// 首页左下：片名、一行资料、两行简介，下面一排按钮。
private struct HeroPanel: View {
    @EnvironmentObject private var model: AppModel
    let hero: HeroStage
    let continued: [ContinueItem]

    var body: some View {
        let item = hero.itemID.flatMap(model.item)
        VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                if let item {
                    HeroWords(item: item, resume: continued.first { $0.ownerID == item.id }).id(item.id)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            if let item { actions(item) }
        }
    }

    /// 骰子一直在同一个位置，可以停在上面连着点。
    private func actions(_ item: ShelfItem) -> some View {
        HStack(spacing: 12) {
            let play = playAction(item)
            Group {
                if let play {
                    Button(action: play.run) { Label(play.name, systemImage: "play.fill") }.buttonStyle(PlayButtonStyle(height: 42))
                } else {
                    Button("详情") { model.open(item.id) }.buttonStyle(GlassButtonStyle())
                }
            }
            .frame(width: 150)
            DiceButton(hero: hero)
            if play != nil { Button { model.open(item.id) } label: { Image(systemName: "info") }.buttonStyle(RoundButtonStyle()).help("详情").accessibilityLabel("详情") }
        }
    }

    private func playAction(_ item: ShelfItem) -> (name: String, run: () -> Void)? {
        if let play = model.playItem(for: item) { return (model.progress[play.id]?.isInProgress == true ? "继续播放" : "播放", { model.play(play) }) }
        if case .album = item.content { return ("播放", { model.playMusic(item) }) }
        return nil
    }
}

/// 随便看看：每点一次换一部没看完的。
private struct DiceButton: View {
    @EnvironmentObject private var model: AppModel
    let hero: HeroStage
    @State private var turns = 0.0

    var body: some View {
        if hero.canRoll(in: model) {
            Button {
                hero.roll(in: model)
                if !Motion.isReduced { withAnimation(.spring(duration: 0.45, bounce: 0)) { turns += 1 } }
            } label: { Image(systemName: "die.face.5.fill").rotationEffect(.degrees(turns * 360)) }
                .buttonStyle(RoundButtonStyle())
                .onHover { if $0 { hero.prepareRoll(in: model) } }
                .help("随便看看").accessibilityLabel("随便看看")
        }
    }
}

/// 和旁边按钮一样高的圆按钮。
struct RoundButtonStyle: ButtonStyle {
    var size: CGFloat = 42
    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, size: size) }
    private struct Inner: View {
        let configuration: Configuration
        let size: CGFloat
        @State private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.white.opacity(configuration.isPressed ? 0.30 : hovering ? 0.24 : 0.14), in: Circle())
                .contentShape(Circle())
                .onHover { hovering = $0 }
        }
    }
}

/// 换片时剧照先动，文字随后从上到下依次浮上来。
private struct HeroWords: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    let resume: ContinueItem?
    @State private var shown = false

    /// 正在看的那一集和剩余时间。
    private var resumeText: String? {
        guard let resume else { return nil }
        var parts: [String] = []
        if case .episode(let s, let e) = resume.content { parts.append(PlayItem.episode(s, e).subtitle ?? "") }
        if resume.isNextUp { parts.append("下一集") } else if let p = model.progress[resume.id] { parts.append("剩 \(Format.duration(p.remaining))") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let notes = model.notes(for: item)
        let facts = [item.year.map(String.init), item.category == .music ? item.artist : item.entry?.makers.prefix(2).joined(separator: "、").nilIfEmpty, notes.genres?.nilIfEmpty, notes.ratings?.imdb.map { "IMDb " + Ratings.outOfTen($0) }]
        VStack(alignment: .leading, spacing: 14) {
            TitleArt(item: item, size: 54).modifier(Rising(order: 0, shown: shown))
            Text(facts.compactMap { $0 }.joined(separator: "  |  ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).modifier(Rising(order: 1, shown: shown))
            if let overview = notes.overview?.nilIfEmpty { Text(overview).font(.system(size: 15)).lineSpacing(5).lineLimit(2).frame(maxWidth: 640, alignment: .leading).modifier(Rising(order: 2, shown: shown)) }
            if let resumeText {
                HStack(spacing: 14) {
                    if let p = resume.flatMap({ model.progress[$0.id] }), p.isInProgress { ProgressBar(fraction: p.fraction, height: 4).frame(width: 150) }
                    Text(resumeText).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
                .modifier(Rising(order: 3, shown: shown))
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 8)
        .onAppear { shown = true }
    }

    private struct Rising: ViewModifier {
        let order: Int
        let shown: Bool
        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown || Motion.isReduced ? 0 : 14)
                .animation(.spring(duration: 0.45, bounce: 0).delay(0.12 + Double(order) * 0.05), value: shown)
        }
    }
}

/// 一排可以左右滑的海报。触控板直接滑，鼠标用右上角的箭头翻。
struct Rail: View, Equatable {
    let title: String
    let items: [ShelfItem]
    var onTitle: (() -> Void)?
    /// 首页第一排：在上面的大图上左右拨，动的是它。
    var isLead = false

    /// 首页别处变了，内容没变的排不用重画。
    nonisolated static func == (a: Rail, b: Rail) -> Bool { a.title == b.title && a.isLead == b.isLead && a.items == b.items }

    /// 滑到哪儿了。只有箭头要变的时候才更新。
    private struct Place: Equatable {
        var first = 0
        var atEnd = false
    }
    @State private var place = Place()
    @State private var width: CGFloat = 0
    @State private var scroller = ScrollHandle()
    @State private var lens = PosterLens(peak: 0.34, reach: 330)
    private let spacing: CGFloat = 20
    private var cardWidth: CGFloat { 150 }
    private var pitch: CGFloat { cardWidth + spacing }

    private var perPage: Int { max(1, Int((width - Theme.margin * 2 + spacing) / pitch)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LensHeader { HStack(spacing: 10) {
                if let onTitle {
                    Button(action: onTitle) {
                        HStack(spacing: 7) {
                            Text(title).font(.system(size: 22, weight: .bold))
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("查看全部\(title)").modifier(heading)
                } else { Text(title).font(.system(size: 22, weight: .bold)).modifier(heading) }
                Spacer()
                if items.count > perPage {
                    arrow("chevron.left", "向左翻", enabled: place.first > 0) { turn(-1) }.modifier(heading)
                    arrow("chevron.right", "向右翻", enabled: !place.atEnd) { turn(1) }.modifier(heading)
                }
            } }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(items) { item in
                        PosterCard(item: item)
                            .frame(width: cardWidth)
                            // 滑到边上的海报慢慢变淡。大小不变，停下来时整排还是齐的。
                            .scrollTransition(.interactive, axis: .horizontal) { card, phase in card.opacity(1 - abs(phase.value) * 0.55) }
                    }
                }
                .scrollTargetLayout()
                .background { ScrollFinder(handle: scroller) }
                .onGeometryChange(for: Place.self) { [pitch, width] content in
                    let f = content.frame(in: .scrollView)
                    return Place(first: max(0, Int(((Theme.margin - f.minX) / pitch).rounded())), atEnd: f.maxX < width - Theme.margin + 2)
                } action: { place = $0 }
                .modifier(LensContent(lens: lens))
            }
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollIndicators(.never)
            .scrollClipDisabled()
            .environment(\.railPitch, pitch)
            .modifier(LensField(lens: lens))
        }
        .modifier(LensRow(lens: lens, scroller: scroller))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { if isLead { HeroSwipe.shared.rail = scroller } }
    }

    private var heading: LensHeading { LensHeading(lens: lens, height: cardWidth * (items.contains { $0.category != .music } ? 1.5 : 1)) }

    private func turn(_ direction: Int) {
        scroller.slide(to: CGFloat(max(0, place.first + direction * perPage)) * pitch)
    }

    private func arrow(_ symbol: String, _ name: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32).background(.white.opacity(0.13), in: Circle()).contentShape(Circle()) }
            .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).help(name).accessibilityLabel(name)
    }
}

struct ContinueRow: View {
    let items: [ContinueItem]
    @State private var lens = PosterLens(peak: 0.16, reach: 520)
    @State private var scroller = ScrollHandle()
    private let spacing: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            LensHeader { Text("继续观看").font(.system(size: 22, weight: .bold)).modifier(LensHeading(lens: lens, height: ContinueCard.width * 9 / 16)) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    // 按片子认，换到下一集时还是同一张卡片。
                    ForEach(items, id: \.ownerID) { ContinueCard(item: $0).transition(.opacity) }
                }
                .background { ScrollFinder(handle: scroller) }
                .modifier(LensContent(lens: lens))
            }
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent).scrollIndicators(.never).scrollClipDisabled()
            .environment(\.railPitch, ContinueCard.width + spacing)
            .modifier(LensField(lens: lens))
        }
        .modifier(LensRow(lens: lens, scroller: scroller))
    }
}

struct ContinueCard: View {
    static let width: CGFloat = 320

    @EnvironmentObject private var model: AppModel
    @Environment(\.heroStage) private var hero
    let item: ContinueItem
    @State private var anchor = CardAnchor()

    private var playItem: PlayItem {
        switch item.content {
        case .movie(let m): return .movie(m)
        case .episode(let s, let e): return .episode(s, e)
        }
    }
    private var art: ArtRequest {
        switch item.content {
        case .movie(let m): return model.item(m.id).map(ArtRequest.backdrop) ?? .backdrop(m)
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
            VStack(alignment: .leading, spacing: 10) {
                Artwork(request: art)
                    .overlay(alignment: .bottom) {
                        if let p = model.progress[item.id], p.isInProgress {
                            ProgressBar(fraction: p.fraction).padding(12)
                                .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 60) }
                        }
                    }
                    .overlay { PlayGlyph() }
                    .modifier(CardFrame())
                    .modifier(CardPicture(anchor: anchor))
                    .frame(width: Self.width, height: Self.width * 9 / 16)
                CardCaption(title: playItem.title, detail: status).frame(width: Self.width)
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("继续播放 \(playItem.title) \(status)")
        .modifier(SelectableCard(anchor: anchor, id: "continue:" + item.ownerID, open: { model.play(playItem) }, focus: { if let shelf = model.item(item.ownerID) { hero?.aim(shelf, in: model) } }))
        .contextMenu {
            Button("从头播放") { model.play(playItem, fromStart: true) }
            Button("标为已看完") { model.setWatched(true, id: item.id, duration: model.duration(of: playItem.file, id: item.id)) }
            Button("打开详情") { model.open(item.ownerID) }
            Divider()
            Button("从继续观看移除") { withAnimation(.spring(duration: 0.35, bounce: 0)) { model.removeFromContinue(item) } }
        }
    }
}

extension AppModel {
    /// 只是不再列出来，进度还在；之后又看过就会回来。
    func removeFromContinue(_ item: ContinueItem) {
        hiddenContinue[item.ownerID] = Date()
        JSONFile.save(hiddenContinue, to: paths.hiddenContinue)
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
    @Environment(\.heroStage) private var hero
    let item: ShelfItem
    /// 片名下面那行，不给就写年份和导演。
    var subtitle: String?
    @State private var dropTargeted = false
    @State private var anchor = CardAnchor()

    private var detail: String {
        if let subtitle { return subtitle }
        if item.category == .music { return item.artist ?? "" }
        if case .series(let s) = item.content { return [s.year.map(String.init), s.seasons.count > 1 ? "\(s.seasons.count) 季" : nil, "\(s.allEpisodes.count) 集"].compactMap { $0 }.joined(separator: " · ") }
        if case .movie(let m) = item.content, let edition = m.edition { return [m.year.map(String.init), edition].compactMap { $0 }.joined(separator: " · ") }
        return [item.year.map(String.init), item.entry?.makers.first].compactMap { $0 }.joined(separator: " · ")
    }

    private func open() { PosterFlight.shared.open(item, from: anchor, in: model) }

    var body: some View {
        let state = model.state(of: item)
        Button(action: open) { PosterFace(item: item, detail: detail, state: state, dropTargeted: dropTargeted, anchor: anchor).equatable() }
        .buttonStyle(CardButtonStyle())
        .modifier(SelectableCard(anchor: anchor, id: item.id, open: open, focus: {
            PosterFlight.shared.prepare(item, in: model)
            hero?.aim(item, in: model)
        }))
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

/// 海报的样子。片库里别的东西变了，自己没变就不重画。
private struct PosterFace: View, Equatable {
    let item: ShelfItem
    let detail: String
    let state: WatchState
    let dropTargeted: Bool
    let anchor: CardAnchor

    nonisolated static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.detail == b.detail && a.state == b.state && a.dropTargeted == b.dropTargeted }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Artwork(request: .card(item)) { anchor.image = $0 }
                .overlay(alignment: .bottom) { if let fraction = state.fraction { ProgressBar(fraction: fraction).padding(10) } }
                .overlay(alignment: .topTrailing) { StatusBadge(state: state).padding(8) }
                .overlay(alignment: .bottomTrailing) { if item.isPlayable, state.fraction == nil { PlayableBadge().padding(9) } }
                .modifier(CardFrame(dropTargeted: dropTargeted))
                .modifier(CardPicture(anchor: anchor))
                .aspectRatio(item.category == .music ? 1 : 2 / 3, contentMode: .fit)
            CardCaption(title: item.title, detail: detail)
        }
    }
}

/// 图片下面的两行字。也画在空位上面，跟着让开时不影响排版。
private struct CardCaption: View {
    let title: String
    let detail: String
    var body: some View {
        Color.clear.frame(height: 35).overlay(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            .modifier(LensCaption())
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
