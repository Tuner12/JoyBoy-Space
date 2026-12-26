import LocalCinemaCore
import SwiftUI

struct TopBar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var store = BrowseStore.shared
    @ObservedObject var typed: TypedQuery
    let raised: Bool
    @FocusState.Binding var typing: Bool
    @Namespace private var tabs
    /// 用方向键选中的那条最近搜索。
    @State private var picked: Int?
    @State private var appeared = Date.distantFuture

    private var selected: AppModel.Tab? { typed.isBlank ? model.tab : nil }
    private var expanded: Bool { typing || !typed.text.isEmpty }
    private var showsRecent: Bool { typing && typed.text.isEmpty && !store.memory.searches.isEmpty }

    var body: some View {
        HStack(spacing: 4) {
            Text("JoyBoy Space").font(.system(size: 14, weight: .bold)).fixedSize().padding(.trailing, 16)
            tabRow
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
        .background {
            // 光标不在搜索框里时，Esc 也能清空搜索。
            if expanded, !typing, model.path.isEmpty { Button("清空搜索") { typed.text = "" }.keyboardShortcut(.cancelAction).opacity(0).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .ignoresSafeArea()
        .onChange(of: model.searchRequests) { typing = true }
        .onAppear { appeared = Date() }
        .onChange(of: typing) {
            picked = nil
            // 窗口刚打开时系统会自己把光标放进搜索框，这不是用户要搜索。
            if typing, Date().timeIntervalSince(appeared) < 0.6 { typing = false }
        }
        // 从结果里点开了一部，这次搜索才算数。
        .onChange(of: model.path) { old, new in if old.isEmpty, !new.isEmpty { typing = false; remember() } }
    }

    // MARK: 标签

    private var tabRow: some View {
        HStack(spacing: 4) {
            ForEach(AppModel.Tab.all, id: \.self) { tab in
                Button { typing = false; model.show(tab) } label: {
                    // 按粗体占位，选中时旁边的标签不会被挤动。
                    Text(tab.title).font(.system(size: 14, weight: .semibold)).hidden()
                        .overlay { Text(tab.title).font(.system(size: 14, weight: selected == tab ? .semibold : .regular)).foregroundStyle(.white.opacity(selected == tab ? 1 : 0.68)).fixedSize() }
                        .padding(.horizontal, 12).frame(height: 26).contentShape(Capsule())
                        .matchedGeometryEffect(id: tab, in: tabs)
                }
                .buttonStyle(.plain).accessibilityLabel(tab.title).accessibilityAddTraits(selected == tab ? .isSelected : [])
            }
        }
        // 只有一块底色，在标签之间滑动；搜索时淡出，停在原来的标签下面。
        .background { Capsule().fill(.white.opacity(0.16)).matchedGeometryEffect(id: model.tab, in: tabs, isSource: false).opacity(selected == nil ? 0 : 1) }
        .animation(.spring(duration: 0.35, bounce: 0), value: selected)
    }

    // MARK: 搜索

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(typing ? 0.85 : 0.6))
            TextField("搜索", text: $typed.text).textFieldStyle(.plain).font(.system(size: 14)).focused($typing)
                .onExitCommand { typed.text = ""; typing = false }
                .onSubmit { if showsRecent, let picked, store.memory.searches.indices.contains(picked) { search(store.memory.searches[picked]) } else { remember() } }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
            if !typed.text.isEmpty {
                Button { typed.text = ""; typing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.55)) }.buttonStyle(.plain).accessibilityLabel("清空搜索").transition(.opacity)
            }
        }
        .padding(.horizontal, 12).frame(width: expanded ? 300 : 180, height: 28)
        .background(.white.opacity(typing ? 0.2 : 0.12), in: Capsule()).background(.black.opacity(0.3), in: Capsule())
        .overlay { Capsule().strokeBorder(.white.opacity(typing ? 0.35 : 0.08)) }
        .contentShape(Capsule()).onTapGesture { typing = true }
        .animation(.spring(duration: 0.28, bounce: 0), value: expanded)
        .overlay(alignment: .topTrailing) {
            if showsRecent { RecentSearches(store: store, picked: $picked, choose: search).offset(y: 38).transition(.opacity.combined(with: .offset(y: -6))) }
        }
        .animation(.spring(duration: 0.25, bounce: 0), value: showsRecent)
    }

    private func move(_ by: Int) -> KeyPress.Result {
        let count = store.memory.searches.count
        guard showsRecent, count > 0 else { return .ignored }
        picked = picked.map { min(count - 1, max(0, $0 + by)) } ?? (by > 0 ? 0 : count - 1)
        return .handled
    }

    private func search(_ text: String) {
        typed.text = text
        store.memory.remember(text)
    }

    private func remember() { store.remember(typed) }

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

/// 搜索框下面的最近搜索。
private struct RecentSearches: View {
    @ObservedObject var store: BrowseStore
    @Binding var picked: Int?
    let choose: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.memory.searches.enumerated()), id: \.element) { i, text in
                HStack(spacing: 10) {
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    Text(text).font(.system(size: 14)).lineLimit(1)
                    Spacer(minLength: 8)
                    Button { withAnimation(.spring(duration: 0.25, bounce: 0)) { picked = nil; store.memory.forget(text) } } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).opacity(picked == i ? 1 : 0)
                }
                .padding(.leading, 12).padding(.trailing, 6).frame(height: 32)
                .background(.white.opacity(picked == i ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { choose(text) }
                .onHover { if $0 { picked = i } else if picked == i { picked = nil } }
                .accessibilityElement(children: .ignore).accessibilityLabel(text).accessibilityAddTraits(.isButton)
                .accessibilityAction { choose(text) }.accessibilityAction(named: "删除") { store.memory.forget(text) }
                .transition(.opacity)
            }
            Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.horizontal, 6).padding(.vertical, 5)
            Button { withAnimation(.spring(duration: 0.25, bounce: 0)) { store.memory.forgetAll() } } label: {
                Text("清空").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.7)).frame(maxWidth: .infinity).frame(height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(6).frame(width: 300)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)) }
        .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
    }
}
