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

    /// 决定墙上内容的全部东西。
    private struct Input: Equatable {
        var shelf: [ShelfItem]
        var progress: [String: WatchProgress]
        var marks: [String: WatchMark]
        var notes: [String: TitleNotes]
        var group: String?
        var filter: WatchStatus?
        var sort: ShelfSort
    }
    private struct Wall {
        /// 能单独看的几组。只有一组时没有。
        var groups: [String]
        var group: String?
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
        let every = model.groups(in: category), names = every.count > 1 ? every.map(\.title) : []
        let group = input.group.flatMap { names.contains($0) ? $0 : nil }
        let groups = group == nil ? every : every.filter { $0.title == group }, all = groups.flatMap(\.items)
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
        return Wall(groups: names, group: group, total: all.count, used: used, filter: filter, sorts: sorts, sort: sort, blocks: blocks, subtitles: subtitles)
    }

    var body: some View {
        let input = Input(shelf: model.shelf, progress: model.progress, marks: model.marks, notes: model.notes, group: model.wallGroups[category], filter: filter, sort: store.memory[sort: category])
        let wall = memo(input) { make(input) }
        BrowsePage(lead: wall.blocks.first?.items.first, raised: $raised, strength: 0.6) { size, tint in
            VStack(alignment: .leading, spacing: 26) {
                header(wall, width: size.width)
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

    /// 页面标题已经写着“电影”，按钮上不再重复。
    private func short(_ group: String) -> String { group.hasSuffix(category.rawValue) && group != category.rawValue ? String(group.dropLast(category.rawValue.count)) : group }

    private func header(_ wall: Wall, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(category.rawValue).font(Theme.display(38)).padding(.trailing, 28)
            HStack(spacing: 12) {
                if !wall.groups.isEmpty {
                    let pick = Binding(get: { wall.group }, set: { group in withAnimation(.spring(duration: 0.4, bounce: 0)) { model.wallGroups[category] = group } })
                    // 窗口窄的时候收成一个菜单。
                    if width >= (wall.used.isEmpty ? 760 : 1120) {
                        ChipBar(chips: wall.groups.map { Chip(id: $0, name: short($0)) }, on: wall.group) { pick.wrappedValue = $0 == wall.group ? nil : $0 }
                    } else {
                        PillMenu(symbol: "square.grid.2x2.fill", name: wall.group.map(short) ?? "全部", title: "分组", choice: pick, options: [(nil, "全部")] + wall.groups.map { ($0, short($0)) })
                    }
                }
                if !wall.used.isEmpty {
                    ChipBar(chips: [Chip(id: nil, name: "全部", count: wall.total)] + wall.used.map { Chip(id: $0.status, name: $0.status.rawValue, count: $0.count) }, on: wall.filter) { status in
                        withAnimation(.spring(duration: 0.4, bounce: 0)) { filter = status }
                    }
                }
            }
            Spacer(minLength: 16)
            PillMenu(symbol: "arrow.up.arrow.down", name: wall.sort.rawValue, title: "排序",
                     choice: Binding(get: { wall.sort }, set: { sort in withAnimation(.spring(duration: 0.45, bounce: 0)) { store.memory[sort: category] = sort } }), options: wall.sorts.map { ($0, $0.rawValue) })
        }
        .frame(height: 50)
    }
}

struct Chip<ID: Hashable>: Identifiable {
    /// 空的是“全部”。
    var id: ID?
    var name: String
    var count: Int?
    var label: some View { Text([name, count.map(String.init)].compactMap { $0 }.joined(separator: " ")).font(.system(size: 13, weight: .semibold)).monospacedDigit().padding(.horizontal, 14).frame(height: 28).fixedSize() }
}

/// 一排可以点的小标签，选中的那个有白底，换选时白底滑过去。
struct ChipBar<ID: Hashable>: View {
    let chips: [Chip<ID>]
    let on: ID?
    let pick: (ID?) -> Void
    @Namespace private var space

    private var isAnyOn: Bool { chips.contains { $0.id == on } }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(chips) { chip in
                Button { pick(chip.id) } label: { chip.label.foregroundStyle(.white.opacity(0.8)).contentShape(Capsule()).matchedGeometryEffect(id: chip.id, in: space) }
                    .buttonStyle(.plain).accessibilityAddTraits(chip.id == on ? .isSelected : [])
            }
        }
        .padding(2)
        .background { if isAnyOn { Capsule().fill(.white.opacity(0.94)).matchedGeometryEffect(id: on, in: space, isSource: false).transition(.opacity) } }
        // 白底滑到哪里，哪里的字就变黑。
        .overlay {
            if isAnyOn {
                HStack(spacing: 2) { ForEach(chips) { $0.label.foregroundStyle(Color(white: 0.08)) } }.padding(2)
                    .mask { Capsule().matchedGeometryEffect(id: on, in: space, isSource: false) }
                    .allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
            }
        }
        .background(.white.opacity(0.1), in: Capsule())
    }
}

/// 写着当前选项的圆角按钮，点开是单选菜单。
struct PillMenu<Value: Hashable>: View {
    let symbol: String
    let name: String
    let title: String
    let choice: Binding<Value>
    let options: [(value: Value, name: String)]

    var body: some View {
        Menu {
            Picker(title, selection: choice) { ForEach(options, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                Text(name).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 14).frame(height: 32).background(.white.opacity(0.1), in: Capsule()).contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(title).accessibilityValue(name)
    }
}
