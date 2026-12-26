import LocalCinemaCore
import SwiftUI

/// 菜单栏的“播放”。所有按键都能在这里查到，界面上就不用写。
struct PlayerCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandMenu("播放") {
            // 有弹窗时按键归弹窗。
            PlayerMenu(player: model.notice == nil ? model.player : nil)
        }
    }

    /// 退出播放时调用。SwiftUI 要等菜单打开才更新，在那之前“N”之类的快捷键还留着，会抢走搜索框里打的字。
    @MainActor static func release() {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == "播放" })?.submenu else { return }
        menu.items.forEach { $0.keyEquivalent = "" }
        DispatchQueue.main.async { menu.delegate?.menuNeedsUpdate?(menu) }
    }

    /// 选文件夹之类的窗口里正在打字：菜单的快捷键先收起来，不然字母会被抢走。
    @MainActor static func standAside() {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == "播放" })?.submenu else { return }
        nonisolated(unsafe) let items = menu.items.filter { !$0.keyEquivalent.isEmpty }
        guard !items.isEmpty else { return }
        let keys = items.map(\.keyEquivalent)
        items.forEach { $0.keyEquivalent = "" }
        // 平常的模式里才放回去：那种窗口开着时不会走到这里。
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { for (item, key) in zip(items, keys) where item.keyEquivalent.isEmpty { item.keyEquivalent = key } }
        }
    }
}

private struct PlayerMenu: View {
    /// 不跟着它刷新：播放位置一秒变四次，菜单用不着重排。
    let player: PlayerController?

    var body: some View {
        item("播放 / 暂停", .space) { $0.togglePlay(from: "菜单") }
        Divider()
        item("快退 10 秒", .leftArrow) { $0.skip(-10) }
        item("快进 10 秒", .rightArrow) { $0.skip(10) }
        item("快退 3 秒", .leftArrow, .option) { $0.skip(-3) }
        item("快进 3 秒", .rightArrow, .option) { $0.skip(3) }
        item("快退 1 分钟", .leftArrow, .shift) { $0.skip(-60) }
        item("快进 1 分钟", .rightArrow, .shift) { $0.skip(60) }
        item("上一帧", ",") { $0.stepFrame(-1) }
        item("下一帧", ".") { $0.stepFrame(1) }
        item("回到跳转前", .delete) { $0.returnToPrevious() }
        Divider()
        Group {
            item("上一集", "p", .shift) { $0.playPrevious() }
            item("下一集", "n") { $0.playNext() }
            item("选集", "e") { $0.toggleEpisodes() }
            Divider()
            item("加快", "]") { $0.changeSpeed(by: 1) }
            item("减慢", "[") { $0.changeSpeed(by: -1) }
            item("原速", "\\") { $0.changeSpeed(to: 1) }
            Divider()
        }
        Group {
            item("调高音量", .upArrow) { $0.changeVolume(by: 0.05) }
            item("调低音量", .downArrow) { $0.changeVolume(by: -0.05) }
            item("静音", "m") { $0.toggleMute() }
            item("对白增强", "d") { $0.toggleDialogue() }
            item("降低响声") { $0.toggleEvened() }
            Divider()
            item("字幕", "c") { $0.toggleSubtitles() }
            item("下一条音轨", "a") { $0.nextAudio() }
            Divider()
        }
        item("小窗播放", "i") { $0.enterSmallWindow() }
        item("铺满", "z") { $0.setFill(!$0.fills) }
        item("截图", "s") { $0.takeFrame() }
        item("拷贝截图", "s", .shift) { $0.takeFrame(toClipboard: true) }
    }

    private func item(_ title: String, _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = [], _ action: @escaping (PlayerController) -> Void) -> some View {
        Button(title) { if let player { action(player) } }
            // 没在播放时连快捷键一起去掉，搜索框里才能打出这些字母。
            .keyboardShortcut(player == nil ? nil : key.map { KeyboardShortcut($0, modifiers: modifiers) })
            .disabled(player == nil)
    }
}
