import LocalCinemaCore
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Theme.base.ignoresSafeArea()
            if let player = model.player {
                PlayerView(controller: player).transition(.opacity)
            } else if model.settings.libraryPath == nil, model.shelf.isEmpty {
                WelcomeView()
            } else {
                BrowseView().opacity(model.path.isEmpty ? 1 : 0).allowsHitTesting(model.path.isEmpty).accessibilityHidden(!model.path.isEmpty)
                if let id = model.path.last {
                    if let item = model.item(id) { TitleView(item: item).id(id).transition(.opacity) } else { Color.clear.onAppear { model.back() } }
                }
            }
        }
        .overlay(alignment: .bottom) { if model.player == nil { MiniPlayer(music: model.music).animation(.spring(duration: 0.35, bounce: 0), value: model.music.item) } }
        .foregroundStyle(.white)
        .animation(.easeInOut(duration: 0.25), value: model.path)
        .animation(.easeInOut(duration: 0.3), value: model.player == nil)
        .alert(item: $model.notice) { Alert(title: Text($0.title), dismissButton: .default(Text("好"))) }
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
