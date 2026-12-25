import AppKit
import AVFoundation
import Combine
import LocalCinemaCore
import os
import SwiftUI

/// 查看方法：log stream --level info --predicate 'subsystem == "local.JoyBoySpace"'
private let log = Logger(subsystem: "local.JoyBoySpace", category: "player")

@MainActor
final class PlayerController: ObservableObject {
    let player = AVPlayer()
    private unowned let model: AppModel
    private let root: URL

    @Published private(set) var item: PlayItem
    @Published private(set) var isPlaying = false
    @Published private(set) var isLoading = true
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var volume: Double
    @Published private(set) var controlsVisible = true
    @Published private(set) var failure: Notice?
    /// 播完后倒数几秒自动播下一集；nil 表示没有在倒数。
    @Published private(set) var countdown: Int?
    /// 按键时屏幕中间短暂出现的提示，例如“+10 秒”。
    @Published private(set) var hint: Hint?

    /// 硬盘休眠后重新转起来要几秒，这时显示转圈。
    @Published private(set) var isBuffering = false
    /// 拖动进度条之前的位置；nil 表示没有在拖。
    @Published private(set) var scrubOrigin: Double?
    let preview = ScrubPreview()
    /// 固定的播放速度，换集后保持，退出播放后恢复 1 倍。
    @Published private(set) var speed = 1.0
    /// 正按住画面或 → 键临时加速。
    @Published private(set) var isBoosting = false
    /// 倍速列表打开时控制条不隐藏。
    @Published var showsSpeeds = false { didSet { if showsSpeeds != oldValue { showControls() } } }

    struct Hint: Equatable {
        var symbol: String
        var text: String
        /// 快退、快进的提示靠左、靠右，不挡画面中间。
        var edge: HorizontalEdge?
    }

    private var media: MediaAsset?
    /// 续播跳转完成之前为 false。这时读到的位置是 0，记下来会把真正的进度冲掉。
    private var canRecord = false
    private var lastRecorded = Date.distantPast
    private var loadTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var itemObservers: [AnyCancellable] = []
    private var observers: [AnyCancellable] = []
    private var keyMonitor: Any?

    init(model: AppModel, root: URL, item: PlayItem, startAt: Double) {
        self.model = model
        self.root = root
        self.item = item
        volume = model.settings.volume
        player.volume = Float(model.settings.volume)
        player.preventsDisplaySleepDuringVideoPlayback = true

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self else { return }
            isBuffering = false
            // 拖动时是我们自己暂停的，松手会接着播，按钮不用跟着变。
            guard !resumeAfterScrub else { return }
            if isPlaying != (status != .paused) { log.info("状态 \(status.rawValue) 位置 \(self.position, format: .fixed(precision: 1))") }
            isPlaying = status != .paused
            if status == .waitingToPlayAtSpecifiedRate { watchForStall() }
            if status == .paused { showControls() } else { scheduleHide() }
        }.store(in: &observers)
        // 播放中硬盘被拔掉。
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.explainFailureIfUnreachable() }.store(in: &observers)

        // 按住加速时切到别的软件，就收不到松手的消息了。
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in
                self?.endBoost()
                self?.rightKeyDown = false
            }.store(in: &observers)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            MainActor.assumeIsolated { event.type == .keyUp ? self?.handleKeyUp(event) == true : self?.handle(event) == true } ? nil : event
        }
        load(item, startAt: startAt)
    }

    // MARK: 载入

    private func load(_ next: PlayItem, startAt: Double) {
        loadTask?.cancel()
        countdownTask?.cancel()
        itemObservers = []
        item = next
        countdown = nil
        failure = nil
        canRecord = false
        isLoading = true
        position = startAt
        duration = model.duration(of: next.file, id: next.id) ?? 0
        settleTask?.cancel()
        endBoost()
        pendingSeek = nil
        isSeeking = false
        awaitingExact = false
        resumeAfterScrub = false
        scrubOrigin = nil
        preview.asset = nil
        showControls()

        let url = next.file.url(in: root), root = root
        loadTask = Task {
            if let problem = await AppModel.check(next.file, root: root) { fail(problem); return }
            do {
                let media = try await Task.detached(priority: .userInitiated) { try MediaAsset(url: url) }.value
                guard try await media.asset.load(.isPlayable) else {
                    fail(Notice(title: "这个视频放不了"))
                    return
                }
                let seconds = try await media.asset.load(.duration).seconds
                guard !Task.isCancelled else { return }
                self.media = media
                preview.asset = media.asset
                duration = seconds
                let playerItem = AVPlayerItem(asset: media.asset)
                observe(playerItem)
                player.replaceCurrentItem(with: playerItem)
                if startAt > 0 {
                    await player.seek(to: CMTime(seconds: min(startAt, max(0, seconds - 5)), preferredTimescale: 600), toleranceBefore: CMTime(seconds: 1, preferredTimescale: 600), toleranceAfter: .zero)
                }
                guard !Task.isCancelled else { return }
                canRecord = true
                isLoading = false
                player.play()
                scheduleHide()
            } catch {
                guard !Task.isCancelled else { return }
                fail(await AppModel.check(next.file, root: root) ?? Notice(title: "视频打不开"))
            }
        }
    }

    private func observe(_ playerItem: AVPlayerItem) {
        let center = NotificationCenter.default
        center.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.finished() }.store(in: &itemObservers)
        center.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: playerItem).receive(on: DispatchQueue.main)
            .sink { [weak self] n in self?.playbackFailed(n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error) }.store(in: &itemObservers)
        playerItem.publisher(for: \.status).filter { $0 == .failed }.receive(on: DispatchQueue.main)
            .sink { [weak self, weak playerItem] _ in self?.playbackFailed(playerItem?.error) }.store(in: &itemObservers)
    }

    // MARK: 出错

    private func fail(_ notice: Notice) {
        saveProgress()
        canRecord = false
        settleTask?.cancel()
        endBoost()
        resumeAfterScrub = false
        scrubOrigin = nil
        isPlaying = false
        player.pause()
        isLoading = false
        failure = notice
        log.error("播放失败：\(notice.title, privacy: .public)")
        showControls()
    }

    private func playbackFailed(_ error: Error?) {
        let current = item
        Task {
            let problem = await AppModel.check(current.file, root: root)
            guard current == item, failure == nil else { return }
            fail(problem ?? Notice(title: "播放中断了"))
        }
    }

    private func explainFailureIfUnreachable() {
        let current = item
        Task {
            if let problem = await AppModel.check(current.file, root: root), current == item, failure == nil { fail(problem) }
        }
    }

    /// 卡住超过几秒时，看看是不是硬盘不见了。
    private func watchForStall() {
        Task {
            try? await Task.sleep(for: .seconds(0.7))
            guard player.timeControlStatus == .waitingToPlayAtSpecifiedRate, failure == nil else { return }
            isBuffering = true
            try? await Task.sleep(for: .seconds(3.3))
            if player.timeControlStatus == .waitingToPlayAtSpecifiedRate { explainFailureIfUnreachable() }
        }
    }

    func retry() { load(item, startAt: model.progress[item.id]?.position ?? 0) }

    // MARK: 进度

    private func tick(_ seconds: Double) {
        guard canRecord, !isSeeking, !awaitingExact, scrubOrigin == nil, seconds.isFinite else { return }
        position = seconds
        if isPlaying, Date().timeIntervalSince(lastRecorded) >= 5 { saveProgress() }
    }

    func saveProgress() {
        guard canRecord, duration > 0 else { return }
        lastRecorded = Date()
        model.record(item, position: position, duration: duration)
    }

    private func finished() {
        position = duration
        saveProgress()
        endBoost()
        canRecord = false
        guard let next = item.next, model.settings.autoPlayNext else {
            model.closePlayer()
            return
        }
        showControls()
        countdown = 8
        countdownTask = Task {
            while let n = countdown, n > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                countdown = n - 1
            }
            if !Task.isCancelled, countdown == 0 { play(next) }
        }
    }

    // MARK: 操作

    func playNext() {
        guard let next = item.next else { return }
        saveProgress()
        play(next)
    }

    private func play(_ next: PlayItem) { load(next, startAt: model.progress[next.id]?.position ?? 0) }

    func togglePlay(from source: String = "按钮") {
        log.info("播放/暂停，来自\(source, privacy: .public)")
        if countdown != nil { playNext(); return }
        guard canRecord, scrubOrigin == nil else { return }
        if resumeAfterScrub {
            // 刚松手、还没落到准确位置时按了暂停。
            resumeAfterScrub = false
            isPlaying = false
            showControls()
            return
        }
        if isPlaying {
            player.pause()
            saveProgress()
        } else { player.play() }
    }

    /// 连按时提示里的秒数会累加，例如“+30 秒”。
    private var skipped = 0.0
    private var lastSkip = Date.distantPast

    func skip(_ seconds: Double, repeating: Bool = false) {
        endBoost()
        if countdown != nil, seconds < 0 { leaveCountdown() }
        // 按住不放时系统每秒会发几十次，放慢一点才停得准。
        guard canRecord, scrubOrigin == nil, !repeating || Date().timeIntervalSince(lastSkip) > 0.1 else { return }
        if hint?.edge == nil || skipped * seconds < 0 { skipped = 0 }
        lastSkip = Date()
        let before = position
        seek(to: before + seconds, exact: !repeating)
        skipped += position - before
        let edge: HorizontalEdge = seconds > 0 ? .trailing : .leading
        let amount = Int(abs(skipped).rounded())
        let text = amount == 0 ? (seconds > 0 ? "已到结尾" : "已到开头") : "\(seconds > 0 ? "+" : "−")\(amount) 秒"
        show(Hint(symbol: seconds > 0 ? "forward.fill" : "backward.fill", text: text, edge: edge))
    }

    private struct SeekTarget {
        var time: Double
        var exact: Bool
    }
    private var isSeeking = false
    private var seekingExactly = false
    private var seekNumber = 0
    private var pendingSeek: SeekTarget?
    /// 已经粗略跳到附近，还要再精确跳一次。
    private var awaitingExact = false
    private var settleTask: Task<Void, Never>?
    /// 拖动时画面跟手靠的是只解关键帧；停住这么久后再补准确的那一帧。
    private static let settleDelay = Duration.milliseconds(140)

    /// `exact` 为 false 时先显示最近的关键帧，很快；手停下来后自动补一次准确的。
    private func seek(to target: Double, exact: Bool = true) {
        guard canRecord, duration > 0 else { return }
        let t = min(max(0, target), max(0, duration - 0.5))
        position = t
        showControls()
        settleTask?.cancel()
        awaitingExact = !exact
        if !exact {
            settleTask = Task {
                try? await Task.sleep(for: Self.settleDelay)
                if !Task.isCancelled { seek(to: t) }
            }
        }
        pendingSeek = SeekTarget(time: t, exact: exact)
        // 精确跳转要解几百帧，有新目标时直接打断；关键帧跳转很快，等它完成，画面才会连续更新。
        if !isSeeking || seekingExactly { runPendingSeek() }
    }

    private func runPendingSeek() {
        guard let target = pendingSeek else { return }
        pendingSeek = nil
        isSeeking = true
        seekingExactly = target.exact
        seekNumber += 1
        let number = seekNumber
        let tolerance = target.exact ? CMTime.zero : CMTime(seconds: 6, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: target.time, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekNumber == number else { return }
                self.isSeeking = false
                if self.pendingSeek != nil { self.runPendingSeek() } else if target.exact, self.scrubOrigin == nil { self.landed(at: target.time) }
            }
        }
    }

    private func landed(at time: Double) {
        guard canRecord else { return }
        log.info("落在 \(time, format: .fixed(precision: 1))，实际 \(self.player.currentTime().seconds, format: .fixed(precision: 1))")
        // 误拖到片尾又拖回来时，不要马上记成“已看完”；真停在片尾，几秒后照常会记。
        if position / duration < WatchPolicy.watchedFraction { saveProgress() } else { lastRecorded = Date() }
        if resumeAfterScrub {
            resumeAfterScrub = false
            player.play()
        }
    }

    // MARK: 拖动进度条

    /// 拖动时自己暂停了播放，落点后接着播。
    private var resumeAfterScrub = false

    /// 按下鼠标。`target` 为 nil 表示按在圆点上，先不动。
    func beginScrub(at target: Double?) {
        endBoost()
        if countdown != nil { leaveCountdown() }
        guard canRecord, duration > 0 else { return }
        scrubOrigin = position
        if let target { position = min(max(0, target), duration) }
        showControls()
    }

    func scrub(to target: Double) {
        guard scrubOrigin != nil else { return }
        if isPlaying, !resumeAfterScrub {
            resumeAfterScrub = true
            player.pause()
        }
        seek(to: target, exact: false)
    }

    /// 松手。`target` 为 nil 表示只在圆点上点了一下，位置不变。
    func endScrub(at target: Double?) {
        guard let origin = scrubOrigin else { return }
        scrubOrigin = nil
        // 从倒数状态点回来时，就算没拖动也要跳一次，才会接着播。
        if let target = target ?? (resumeAfterScrub ? origin : nil) { seek(to: target) } else { scheduleHide() }
    }

    /// 拖动中按 Esc：回到拖动前的位置。
    private func cancelScrub() {
        guard let origin = scrubOrigin else { return }
        endScrub(at: origin)
    }

    /// 倒数下一集时往回拖或快退：不跳下一集，从那里接着放。
    private func leaveCountdown() {
        countdownTask?.cancel()
        countdown = nil
        canRecord = true
        resumeAfterScrub = true
        isPlaying = true
    }

    func changeVolume(by delta: Double) { setVolume(volume + delta) }

    func setVolume(_ value: Double) {
        volume = (min(1, max(0, value)) * 100).rounded() / 100
        player.volume = Float(volume)
        model.settings.volume = volume
        show(Hint(symbol: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", text: "音量 \(Int((volume * 100).rounded()))%"))
    }

    // MARK: 倍速

    static let speeds = [2, 1.5, 1.25, 1, 0.75, 0.5]
    var boostSpeed: Double { speed >= 2 ? 3 : 2 }

    func setSpeed(_ value: Double) {
        speed = value
        // play() 按 defaultRate 播放，之后暂停再继续也保持这个速度。
        player.defaultRate = Float(value)
        if player.rate != 0, !isBoosting { player.rate = Float(value) }
    }

    /// 按住时临时加速。没在播放时不加速，返回 false。
    @discardableResult
    func beginBoost() -> Bool {
        guard canRecord, isPlaying, scrubOrigin == nil, !resumeAfterScrub, countdown == nil else { return false }
        isBoosting = true
        controlsVisible = false
        player.rate = Float(boostSpeed)
        return true
    }

    func endBoost() {
        guard isBoosting else { return }
        isBoosting = false
        if player.rate != 0 { player.rate = Float(speed) }
    }

    private var volumeBeforeMute = 0.5

    func toggleMute() {
        if volume > 0 {
            volumeBeforeMute = volume
            setVolume(0)
        } else { setVolume(volumeBeforeMute) }
    }

    func toggleFullScreen() { WindowControl.toggleFullScreen() }

    func exit() { model.closePlayer() }

    // MARK: 键盘

    private func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty, model.notice == nil else { return false }
        switch event.keyCode {
        case 49: if !event.isARepeat { togglePlay(from: "空格键") }
        case 36, 76: if countdown != nil { playNext() }
        case 123: skip(-10, repeating: event.isARepeat)
        case 124:
            // 和 B 站一样：点一下快进，按住是倍速。所以要等松手才知道是哪一种。
            if event.isARepeat { if rightKeyDown, !isBoosting { beginBoost() } } else { rightKeyDown = true }
        case 125: changeVolume(by: -0.05)
        case 126: changeVolume(by: 0.05)
        case 53: if !event.isARepeat { if scrubOrigin != nil { cancelScrub() } else { exit() } }
        case 46: if !event.isARepeat { toggleMute() }
        case 45: if !event.isARepeat { playNext() }
        case 3: if !event.isARepeat { toggleFullScreen() }
        default: return false
        }
        return true
    }

    private var rightKeyDown = false

    private func handleKeyUp(_ event: NSEvent) -> Bool {
        guard event.keyCode == 124, rightKeyDown else { return false }
        rightKeyDown = false
        if isBoosting { endBoost() } else { skip(10) }
        return true
    }

    // MARK: 控制条显隐

    /// 鼠标停在控制条上时多留一会儿，但不会一直不消失。
    var pointerOverControls = false

    func showControls() {
        // 按住加速时手会抖，不要因此弹出控制条挡画面。
        guard !isBoosting else { return }
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(pointerOverControls ? 6 : 2.8))
            guard !Task.isCancelled, isPlaying, scrubOrigin == nil, !showsSpeeds, countdown == nil, failure == nil, !isLoading else { return }
            controlsVisible = false
            pointerOverControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func show(_ value: Hint) {
        hint = value
        hintTask?.cancel()
        hintTask = Task {
            try? await Task.sleep(for: .seconds(0.9))
            if !Task.isCancelled { hint = nil }
        }
    }

    // MARK: 收尾

    func shutDown() {
        saveProgress()
        canRecord = false
        preview.asset = nil
        [loadTask, countdownTask, hideTask, hintTask, settleTask].forEach { $0?.cancel() }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        itemObservers = []
        observers = []
        // 关掉文件，硬盘才能正常推出。
        player.replaceCurrentItem(with: nil)
        media = nil
        NSCursor.setHiddenUntilMouseMoves(false)
    }
}

/// 播放时自动进入全屏，退出播放时恢复原样；用户本来就在全屏则不动。
@MainActor
enum WindowControl {
    private static var enteredByPlayer = false
    private static var observer: AnyCancellable?

    private static var window: NSWindow? { NSApp.windows.first { $0.canBecomeMain && $0.styleMask.contains(.resizable) } }
    private static func isFullScreen(_ w: NSWindow) -> Bool { w.styleMask.contains(.fullScreen) }

    static func toggleFullScreen() {
        enteredByPlayer = false
        window?.toggleFullScreen(nil)
    }

    static func playerAppeared() {
        guard AppModel.shared.settings.autoFullScreen, let window, !isFullScreen(window) else { return }
        enteredByPlayer = true
        // 进入全屏的动画还没结束就按了 Esc 时，等动画完再退出来。
        observer = NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification, object: window).sink { _ in
            MainActor.assumeIsolated { if AppModel.shared.player == nil { playerDisappeared() } }
        }
        window.toggleFullScreen(nil)
    }

    static func playerDisappeared() {
        guard enteredByPlayer, let window, isFullScreen(window) else { return }
        enteredByPlayer = false
        window.toggleFullScreen(nil)
    }
}
