import LocalCinemaCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    /// 一层详情页。下面的留着，返回时还停在原来的地方。
    private struct Page: Identifiable {
        var depth: Int
        var itemID: String
        var id: String { "\(depth)|\(itemID)" }
    }
    private var pages: [Page] { model.path.enumerated().suffix(3).map { Page(depth: $0.offset + 1, itemID: $0.element) } }

    var body: some View {
        ZStack {
            Theme.base.ignoresSafeArea()
            if let player = model.player {
                PlayerView(controller: player).transition(.opacity)
            } else if model.settings.libraryPath == nil, model.shelf.isEmpty {
                WelcomeView()
            } else {
                BrowseView().modifier(Layer(isTop: model.path.isEmpty))
                ForEach(pages) { page in
                    let isTop = page.depth == model.path.count
                    if let item = model.item(page.itemID) {
                        TitleView(item: item)
                            .environment(\.posterScope, .detail(page.depth))
                            .allowsHitTesting(!PosterFlight.shared.isTakingOff).disabled(!isTop)
                            .modifier(Layer(isTop: isTop))
                            .transition(.opacity)
                    } else if isTop { Color.clear.onAppear { model.back() } }
                }
            }
        }
        .overlay(alignment: .bottom) { if model.player == nil { MiniPlayer(music: model.music).animation(.spring(duration: 0.35, bounce: 0), value: model.music.item) } }
        .overlay { if model.player == nil { FlightDeck(model: model).ignoresSafeArea().allowsHitTesting(false) } }
        .foregroundStyle(.white)
        .onChange(of: model.path) { old, new in PosterFlight.shared.pathChanged(from: old, to: new, model: model) }
        .onChange(of: model.scope) { if model.path.isEmpty, $0.isBrowsing, $0 != $1 { PosterNavigator.shared.clear() } }
        .onChange(of: model.query) { PosterNavigator.shared.clear() }
        .animation(.easeInOut(duration: 0.25), value: model.path)
        .animation(.easeInOut(duration: 0.3), value: model.player == nil)
        .alert(item: $model.notice) { Alert(title: Text($0.title), dismissButton: .default(Text("好"))) }
    }

}

/// 新的一层在上面淡入，底下那层等它盖满了才收起来，中间不会暗一下。
private struct Layer: ViewModifier {
    let isTop: Bool
    func body(content: Content) -> some View {
        content
            .opacity(isTop ? 1 : 0)
            .animation(isTop ? nil : .linear(duration: 0.01).delay(0.27), value: isTop)
            .allowsHitTesting(isTop).accessibilityHidden(!isTop)
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            Text("选择你的片库").font(Theme.display(46))
            Button { model.chooseLibraryFolder() } label: { Label("选择文件夹…", systemImage: "folder.fill") }.buttonStyle(PlayButtonStyle()).frame(width: 300)
        }
        .padding(80)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background(alignment: .topTrailing) {
            // 从右上角打下来的放映机光束。
            Canvas { ctx, size in
                var beam = Path()
                beam.move(to: CGPoint(x: size.width, y: 0))
                beam.addLine(to: CGPoint(x: size.width * 0.12, y: size.height * 0.62))
                beam.addLine(to: CGPoint(x: size.width * 0.62, y: size.height * 1.05))
                beam.closeSubpath()
                ctx.addFilter(.blur(radius: 60))
                ctx.fill(beam, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.80, blue: 0.62).opacity(0.55), .clear]), startPoint: CGPoint(x: size.width, y: 0), endPoint: CGPoint(x: size.width * 0.3, y: size.height * 0.85)))
            }
            .ignoresSafeArea()
        }
    }
}

/// 片库读不到时的提示：一句话加一个按钮。
struct ProblemBanner: View {
    @EnvironmentObject private var model: AppModel
    let problem: LibraryError

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(systemName: icon).font(.system(size: 24)).foregroundStyle(Theme.accent).frame(width: 34)
            Text(problem.title).font(.system(size: 16, weight: .semibold))
            Spacer(minLength: 12)
            action.buttonStyle(GlassButtonStyle(height: 36)).fixedSize()
        }
        .padding(20)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent.opacity(0.5)) }
    }

    @ViewBuilder private var action: some View {
        switch problem {
        case .notFound(_, _?), .unreadable: Button("重试") { model.refresh() }
        case .notFound, .notALibrary: Button("重新选择…") { model.chooseLibraryFolder() }
        // 改完权限回到软件时会自动重新读取。
        case .permissionDenied: Button("打开系统设置") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) }
        }
    }

    private var icon: String {
        switch problem {
        case .notFound: return "externaldrive.badge.xmark"
        case .permissionDenied: return "lock.fill"
        case .notALibrary: return "folder.badge.questionmark"
        case .unreadable: return "exclamationmark.triangle.fill"
        }
    }
}
