import LocalCinemaCore
import SwiftUI

/// 首页、分类海报墙和搜索结果，共用顶上的标签和搜索框。
struct BrowseView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var typed: TypedQuery
    @State private var homeRaised = false
    @State private var wallRaised = false
    @State private var searchRaised = false
    @FocusState private var typing: Bool

    init() { typed = AppModel.shared.typed }

    private var searching: Bool { !typed.isBlank }

    var body: some View {
        ZStack {
            // 首页一直留着，分类页在搜索时也留着，回来时还停在原来的位置。
            keep(HomeView(raised: $homeRaised), !searching && model.tab == .home)
            if case .wall(let category) = model.tab { keep(WallView(category: category, raised: $wallRaised), !searching).id(category).transition(.opacity) }
            if searching { SearchPage(typed: typed, raised: $searchRaised).environment(\.posterScope, .search).transition(.opacity) }
        }
        // 点页面上任何地方，搜索框就收起来。
        .simultaneousGesture(TapGesture().onEnded { typing = false })
        .overlay(alignment: .top) { TopBar(typed: typed, raised: searching ? searchRaised : model.tab == .home ? homeRaised : wallRaised, typing: $typing) }
        .animation(.easeInOut(duration: 0.22), value: searching)
        .animation(.easeInOut(duration: 0.22), value: model.tab)
    }

    private func keep(_ page: some View, _ visible: Bool) -> some View { page.opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible) }
}

/// 一个分类的全部海报，按地区或类型分组；筛选或换了排序之后连成一片。
struct WallView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var store = BrowseStore.shared
    let category: LocalCinemaCore.Category
    @Binding var raised: Bool
    @State private var filter: WatchStatus?
    @State private var memo = Memo<Input, Wall>()
    @Namespace private var chips

    /// 决定墙上内容的全部东西。
    private struct Input: Equatable {
        var shelf: [ShelfItem]
        var progress: [String: WatchProgress]
        var marks: [String: WatchMark]
        var notes: [String: TitleNotes]
        var filter: WatchStatus?
        var sort: ShelfSort
    }
    private struct Wall {
        var total: Int
        /// 这个分类里真有的标记，一个都没标时整排不出现。
        var used: [(status: WatchStatus, count: Int)]
        var filter: WatchStatus?
        var sorts: [ShelfSort]
        var sort: ShelfSort
        var blocks: [PosterBlock]
        /// 按什么排，海报下面就写什么。
        var subtitles: [String: String]
        var isFew: Bool { filter != nil && blocks[0].items.count <= 6 }
    }

    private func make(_ input: Input) -> Wall {
        let groups = model.groups(in: category), all = groups.flatMap(\.items)
        let status = category == .music ? [:] : Dictionary(all.compactMap { i in model.state(of: i).status.map { (i.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let used = WatchStatus.allCases.map { s in (status: s, count: status.values.filter { $0 == s }.count) }.filter { $0.count > 0 }
        let facts = Dictionary(all.map { ($0.id, model.sortFacts(for: $0)) }, uniquingKeysWith: { a, _ in a })
        let sorts = ShelfSort.available(for: all, facts: facts), sort = sorts.contains(input.sort) ? input.sort : .standard
        let filter = used.contains { $0.status == input.filter } ? input.filter : nil
        let blocks: [PosterBlock]
        if filter == nil, sort == .standard { blocks = groups.map { PosterBlock(title: groups.count > 1 ? $0.title : nil, items: $0.items) } }
        else { blocks = [PosterBlock(items: sort.sorted(filter == nil ? all : all.filter { status[$0.id] == filter }, facts: facts))] }
        let subtitles = Dictionary(all.compactMap { i -> (String, String)? in
            switch sort {
            case .rating: return facts[i.id]?.rating.map { (i.id, ([Ratings.outOfTen($0)] + [i.year.map(String.init)].compactMap { $0 }).joined(separator: " · ")) }
            case .year where category == .music: return i.year.map { (i.id, [String($0), i.artist].compactMap { $0 }.joined(separator: " · ")) }
            default: return nil
            }
        }, uniquingKeysWith: { a, _ in a })
        return Wall(total: all.count, used: used, filter: filter, sorts: sorts, sort: sort, blocks: blocks, subtitles: subtitles)
    }

    var body: some View {
        let input = Input(shelf: model.shelf, progress: model.progress, marks: model.marks, notes: model.notes, filter: filter, sort: store.memory[sort: category])
        let wall = memo(input) { make(input) }
        BrowsePage(lead: wall.blocks.first?.items.first, raised: $raised, strength: 0.6) { size, tint in
            VStack(alignment: .leading, spacing: 26) {
                header(wall)
                PosterWall(blocks: wall.blocks, subtitles: wall.subtitles, width: size.width - Theme.margin * 2, viewport: size.height, room: size.height - 190)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 78)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 筛完只剩几部时，后面隐约铺着第一部的剧照。
            .background(alignment: .top) {
                if wall.isFew, let lead = wall.blocks.first?.items.first { StillBackdrop(item: lead, tint: tint, size: size, height: size.height, dim: 0.62).transition(.opacity) }
            }
        }
    }

    private func header(_ wall: Wall) -> some View {
        HStack(spacing: 0) {
            Text(category.rawValue).font(Theme.display(38)).padding(.trailing, 28)
            if !wall.used.isEmpty {
                let all = [Chip(name: "全部", count: wall.total)] + wall.used.map { Chip(status: $0.status, name: $0.status.rawValue, count: $0.count) }
                HStack(spacing: 2) { ForEach(all) { chip($0, on: wall.filter == $0.status) } }
                    .padding(2)
                    .background { Capsule().fill(.white.opacity(0.94)).matchedGeometryEffect(id: wall.filter, in: chips, isSource: false) }
                    // 白底滑到哪里，哪里的字就变黑。
                    .overlay {
                        HStack(spacing: 2) { ForEach(all) { $0.label.foregroundStyle(Color(white: 0.08)) } }.padding(2)
                            .mask { Capsule().matchedGeometryEffect(id: wall.filter, in: chips, isSource: false) }
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .background(.white.opacity(0.1), in: Capsule())
            }
            Spacer(minLength: 16)
            sortMenu(wall)
        }
        .frame(height: 50)
    }

    private struct Chip: Identifiable {
        var status: WatchStatus?
        var name: String
        var count: Int
        var id: String { name }
        var label: some View { Text("\(name) \(count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().padding(.horizontal, 14).frame(height: 28) }
    }

    private func chip(_ chip: Chip, on: Bool) -> some View {
        Button { withAnimation(.spring(duration: 0.4, bounce: 0)) { filter = chip.status } } label: {
            chip.label.foregroundStyle(.white.opacity(0.8)).contentShape(Capsule()).matchedGeometryEffect(id: chip.status, in: chips)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sortMenu(_ wall: Wall) -> some View {
        Menu {
            Picker("排序", selection: Binding(get: { wall.sort }, set: { sort in withAnimation(.spring(duration: 0.45, bounce: 0)) { store.memory[sort: category] = sort } })) {
                ForEach(wall.sorts, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .bold))
                Text(wall.sort.rawValue).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 14).frame(height: 32).background(.white.opacity(0.1), in: Capsule()).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("排序").accessibilityValue(wall.sort.rawValue)
    }
}
