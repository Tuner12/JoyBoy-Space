import AppKit
import LocalCinemaCore
import SwiftUI

@main
struct LocalCinemaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("JoyBoy Space", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 940, minHeight: 620)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .textEditing) {
                Button("搜索") { model.path.isEmpty ? () : model.show(model.tab); model.searchRequests += 1 }.keyboardShortcut("f").disabled(model.player != nil)
            }
            PlayerCommands(model: model)
            CommandMenu("片库") {
                Button("刷新片库") { model.refresh() }
                    .keyboardShortcut("r")
                    .disabled(model.isScanning)
                Button(model.root == nil ? "选择片库文件夹…" : "更换片库文件夹…") { model.chooseLibraryFolder() }
                    .keyboardShortcut("o")
                Divider()
                Toggle("自动播放下一集", isOn: $model.settings.autoPlayNext)
                Toggle("播放时自动全屏", isOn: $model.settings.autoFullScreen)
                Button("在访达中显示本机数据") { NSWorkspace.shared.activateFileViewerSelecting([model.paths.root]) }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // 在全屏播放时退出软件，下次仍以普通窗口打开。
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
    }

    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.windows.forEach { $0.isRestorable = false } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.player?.saveProgress() }
    }
}
