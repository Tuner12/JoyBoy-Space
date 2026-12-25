import LocalCinemaCore
import SwiftUI

/// 首页、分类海报墙和搜索结果，共用顶上的标签和搜索框。
struct BrowseView: View {
    @EnvironmentObject private var model: AppModel
    @State private var homeRaised = false
    @State private var pageRaised = false

    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack {
            // 一直留着首页，回来时还停在原来的位置。
            HomeView(raised: $homeRaised).opacity(!searching && model.tab == .home ? 1 : 0).allowsHitTesting(!searching && model.tab == .home).accessibilityHidden(searching || model.tab != .home)
            if searching { SearchResults(raised: $pageRaised).transition(.opacity) }
            else if case .wall(let category) = model.tab { WallView(category: category, raised: $pageRaised).id(category).transition(.opacity) }
        }
        .overlay(alignment: .top) { TopBar(raised: !searching && model.tab == .home ? homeRaised : pageRaised) }
        .animation(.easeInOut(duration: 0.22), value: searching)
        .animation(.easeInOut(duration: 0.22), value: model.tab)
    }
}

struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    let raised: Bool
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text("JoyBoy Space").font(.system(size: 14, weight: .bold)).fixedSize().padding(.trailing, 16)
            ForEach(AppModel.Tab.all, id: \.self) { tab in
                let selected = model.tab == tab && model.query.isEmpty
                Button { model.show(tab) } label: {
                    Text(tab.title).font(.system(size: 14, weight: selected ? .semibold : .regular)).foregroundStyle(.white.opacity(selected ? 1 : 0.68))
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(.white.opacity(selected ? 0.16 : 0), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 16)
            searchField
            HStack(spacing: 12) {
                Button { model.refresh() } label: {
                    if model.isScanning { ProgressView().controlSize(.small).frame(width: 18) } else { Image(systemName: "arrow.clockwise").frame(width: 18) }
                }
                .help("刷新片库").accessibilityLabel("刷新片库").disabled(model.isScanning)
                settings
            }
            .buttonStyle(.borderless).menuStyle(.borderlessButton).font(.system(size: 15, weight: .medium)).padding(.leading, 14)
        }
        .padding(.leading, 84).padding(.trailing, 24)
        // 和窗口左上角的红黄绿按钮在同一条中线上
        .frame(height: 34)
        .background(alignment: .top) {
            Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.35)).frame(height: 48)
                .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
                .opacity(raised ? 1 : 0).animation(.easeOut(duration: 0.2), value: raised)
        }
        .background(alignment: .top) { LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).frame(height: 76, alignment: .top).allowsHitTesting(false) }
        .ignoresSafeArea()
        .onChange(of: model.searchRequests) { typing = true }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            TextField("搜索", text: $model.query).textFieldStyle(.plain).font(.system(size: 14)).focused($typing)
                .onExitCommand { model.query = ""; typing = false }
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.55)) }.buttonStyle(.plain).accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 12).frame(width: typing || !model.query.isEmpty ? 280 : 200, height: 28)
        .background(.white.opacity(typing ? 0.2 : 0.12), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(typing ? 0.35 : 0.08)) }
        .contentShape(Capsule()).onTapGesture { typing = true }
        .animation(.spring(duration: 0.3, bounce: 0), value: typing)
    }

    private var settings: some View {
        Menu {
            Toggle("自动播放下一集", isOn: $model.settings.autoPlayNext)
            Toggle("播放时自动全屏", isOn: $model.settings.autoFullScreen)
            Divider()
            Button(model.root == nil ? "选择片库文件夹…" : "更换片库文件夹…") { model.chooseLibraryFolder() }
            let unsupported = model.library.unsupportedFiles
            if !unsupported.isEmpty {
                Menu("\(unsupported.count) 个文件格式不支持") { ForEach(unsupported.prefix(20), id: \.self) { Text(URL(fileURLWithPath: $0).lastPathComponent) } }
            }
        } label: { Image(systemName: "gearshape") }
            .menuIndicator(.hidden).fixedSize().help("设置").accessibilityLabel("设置")
    }
}

/// 一个分类的全部海报，按地区或类型分组。
struct WallView: View {
    @EnvironmentObject private var model: AppModel
    let category: LocalCinemaCore.Category
    @Binding var raised: Bool
    @State private var filter: WatchStatus?

    var body: some View {
        let all = model.shelf.filter { $0.category == category }
        // 只列出这个分类里真有的标记，一个都没标时整排不出现。
        let used = category == .music ? [] : WatchStatus.allCases.filter { s in all.contains { model.state(of: $0).status == s } }
        let picked = filter.flatMap { used.contains($0) ? $0 : nil }
        let groups = model.groups(in: category).compactMap { g -> (title: String, items: [ShelfItem])? in
            let items = picked == nil ? g.items : g.items.filter { model.state(of: $0).status == picked }
            return items.isEmpty ? nil : (g.title, items)
        }
        PosterPage(title: category.rawValue, groups: groups.map { (groups.count > 1 || picked != nil && category != .anime ? $0.title : nil, $0.items) }, raised: $raised) {
            if !used.isEmpty {
                HStack(spacing: 6) {
                    chip("全部", all.count, picked == nil) { filter = nil }
                    ForEach(used, id: \.self) { s in chip(s.rawValue, all.filter { model.state(of: $0).status == s }.count, picked == s) { filter = s } }
                }
            }
        }
    }

    private func chip(_ name: String, _ count: Int, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("\(name) \(count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(on ? Color(white: 0.08) : .white.opacity(0.8))
                .padding(.horizontal, 14).frame(height: 30).background(.white.opacity(on ? 0.94 : 0.12), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SearchResults: View {
    @EnvironmentObject private var model: AppModel
    @Binding var raised: Bool
    var body: some View {
        let found = model.results
        let groups = LocalCinemaCore.Category.allCases.compactMap { c in
            let items = found.filter { $0.category == c }
            return items.isEmpty ? nil : (title: c.rawValue as String?, items: items)
        }
        // 最相关的那一类排在最前面。
        .sorted { a, b in (found.firstIndex(of: a.items[0]) ?? 0) < (found.firstIndex(of: b.items[0]) ?? 0) }
        PosterPage(title: found.isEmpty ? "没有找到“\(model.query)”" : nil, groups: groups, raised: $raised) {}
    }
}

private struct PosterPage<Filters: View>: View {
    @EnvironmentObject private var model: AppModel
    let title: String?
    let groups: [(title: String?, items: [ShelfItem])]
    @Binding var raised: Bool
    @ViewBuilder var filters: Filters

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 40) {
                if let title { Text(title).font(Theme.display(40)).padding(.bottom, -10) }
                filters
                ForEach(groups.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 18) {
                        if let name = groups[i].title { Text(name).font(.system(size: 20, weight: .bold)) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 22, alignment: .top)], alignment: .leading, spacing: 28) {
                            ForEach(groups[i].items) { PosterCard(item: $0) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 88).padding(.bottom, 110)
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -20 } action: { raised = $0 }
        }
        .background(Theme.base)
        .ignoresSafeArea()
    }
}
