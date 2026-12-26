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
    @Published private(set) var chrome = PlayerChrome.full
    /// 单独出现的时间线贴着底边；从完整控制栏收成时间线时留在原处，拖着它才不会跑。
    @Published private(set) var timelineIsLow = false
    var controlsVisible: Bool { chrome == .full }
    @Published private(set) var failure: Notice?
    /// 播完后倒数几秒自动播下一集；nil 表示没有在倒数。
    @Published private(set) var countdown: Int?
    /// 放到头了，停在最后一帧，没有在倒数。
    @Published private(set) var hasEnded = false
    /// 这一部已经放到头，往回跳就接着放。
    private var isOver: Bool { countdown != nil || hasEnded }
    /// 按键时短暂出现的提示：快退、快进在左右两侧，音量之类在上方，画面中间不放东西。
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
    /// 打开着的列表，同一时间只有一个。打开时控制条不隐藏。
    @Published var panel: Panel? {
        didSet {
            guard panel != oldValue else { return }
            // 选集会盖住进度条，松手的消息就收不到了。
            if panel != nil { cancelScrub() }
            episodeCursor = nil
            react(to: .pointerMoved)
        }
    }
    var showsSpeeds: Bool {
        get { panel == .speeds }
        set { panel = newValue ? .speeds : nil }
    }
    enum Panel { case speeds, tracks, more, episodes }

    /// 画面归播放器所有，不随界面重建，进出小窗时才不会断。
    let surface = VideoSurface.Surface()
    let tracks: PlayerTracks
    let smallWindow: SmallWindow
    private let remote = VideoRemote()
    private let sound = DialogueBoost()
    /// 正在小窗里播放，主窗口是片库。
    var isFloating: Bool { model.floating === self }

    /// 定时停止，换集后继续有效。
    @Published private(set) var sleep: SleepTimer?

    struct Hint: Equatable {
        var symbol: String
        var text: String
        var edge: HorizontalEdge?
        /// 点一下在访达里显示的文件。
        var file: URL?
    }

    private var media: MediaAsset?
    /// 续播跳转完成之前为 false。这时读到的位置是 0，记下来会把真正的进度冲掉。
    private var canRecord = false
    private var lastRecorded = Date.distantPast
    private var loadTask: Task<Void, Never>?
    /// 载入完先停在那里，不自己放起来。
    private var startsPaused = false
    private var countdownTask: Task<Void, Never>?
    private var hideTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var itemObservers: [AnyCancellable] = []
    private var observers: [AnyCancellable] = []
    private var keyMonitor: Any?

    init(model: AppModel, root: URL, item: PlayItem, startAt: Double, fromStart: Bool = false) {
        self.model = model
        self.root = root
        self.item = item
        tracks = PlayerTracks(player: player, store: model.paths.tracks)
        surface.playerLayer.player = player
        smallWindow = SmallWindow(layer: surface.playerLayer)
        volume = model.settings.volume
        applyVolume()
        player.preventsDisplaySleepDuringVideoPlayback = true
        sound.set(dialogue: boostsDialogue, evened: evensLoudness)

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
            // 停在最后一帧时，在小窗里用系统的按钮又放了起来。
            if player.timeControlStatus == .playing, hasEnded {
                hasEnded = false
                canRecord = true
            }
            if status == .waitingToPlayAtSpecifiedRate { watchForStall() }
            if status == .playing { self.model.music.pause() }
            remote.update()
        }.store(in: &observers)
        // 播放中硬盘被拔掉。
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.explainFailureIfUnreachable() }.store(in: &observers)

        // 合上盖子、电脑睡眠或屏幕关掉时停下，醒来接着刚才的地方看。
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name).sink { [weak self] _ in self?.rest() }.store(in: &observers)
        }

        // 按着键时切到别的软件，就收不到松手的消息了。
        NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)
            .sink { [weak self] _ in self?.releaseKeys() }.store(in: &observers)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) == true } ? nil : event
        }
        surface.input = self
        watchFullScreen()
        connectSmallWindow()

        // 小窗里还放着别的：先记好进度收掉。放的就是这一部时，从那里接着看，除非说了从头放。
        if let old = model.floating {
            let place = !fromStart && old.item == item && old.failure == nil && old.position > 0 ? old.position : nil
            old.endFloating()
            remote.start(self)
            if let place { load(item, startAt: place); return }
        }
        remote.start(self)
        resume(item, at: startAt)
    }

    // MARK: 载入

    /// 接着上次的地方看，往回退几秒。
    private func resume(_ next: PlayItem, at place: Double) {
        let rewind = model.progress[next.id].map { ResumePolicy.rewind(afterLeaving: Date().timeIntervalSince($0.updatedAt)) } ?? 0
        load(next, startAt: max(0, place - rewind))
        heldPlace = place
    }

    private func load(_ next: PlayItem, startAt: Double) {
        loadTask?.cancel()
        countdownTask?.cancel()
        itemObservers = []
        item = next
        countdown = nil
        hasEnded = false
        trail = JumpTrail()
        failure = nil
        canRecord = false
        isLoading = true
        startsPaused = false
        position = startAt
        duration = model.duration(of: next.file, id: next.id) ?? 0
        endBoost()
        stopSeeking()
        scrubOrigin = nil
        returnPoint = nil
        endingTask?.cancel()
        endingTask = nil
        ending = nil
        heldPlace = nil
        paused = nil
        preview.asset = nil
        tracks.reset()
        gain = 1
        react(to: .started)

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
                remote.update()
                let playerItem = AVPlayerItem(asset: media.asset)
                observe(playerItem)
                await tracks.prepare(playerItem, video: url, key: next.collectionID)
                await sound.prepare(playerItem)
                guard !Task.isCancelled else { return }
                player.replaceCurrentItem(with: playerItem)
                if startAt > 0 {
                    await player.seek(to: CMTime(seconds: min(startAt, max(0, seconds - 5)), preferredTimescale: 600), toleranceBefore: CMTime(seconds: 1, preferredTimescale: 600), toleranceAfter: .zero)
                }
                guard !Task.isCancelled else { return }
                canRecord = true
                isLoading = false
                if startsPaused {
                    isPlaying = false
                    react(to: .paused)
                    return
                }
                player.play()
                react(to: .started)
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
        panel = nil
        react(to: .started)
        // 小窗里没有地方显示错误和重试。
        if isFloating { leaveSmallWindow() }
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
        trail.played(from: position, to: seconds, duration: duration, record: model.progress[item.id])
        position = seconds
        if let heldPlace, seconds >= heldPlace { self.heldPlace = nil }
        fadeTowardsEnd()
        findEnding()
        if isPlaying, Date().timeIntervalSince(lastRecorded) >= 5 { saveProgress() }
    }

    func saveProgress() {
        guard canRecord, duration > 0 else { return }
        lastRecorded = Date()
        // 拖到一半的位置不算数。
        let place = max(scrubOrigin ?? position, heldPlace ?? 0)
        // 刚跳到片尾就走开，不算看完，记录还是跳之前的样子。
        if let origin = trail.overshoot(at: place, duration: duration) { putBack(origin) } else { model.record(item, position: place, duration: duration) }
    }

    private var trail = JumpTrail()

    private func putBack(_ origin: JumpTrail.Origin) {
        model.restore(origin.record, id: item.id)
        // 几秒存一次，原来的记录可能旧一点。
        if origin.place >= WatchPolicy.minimumPosition { model.record(item, position: origin.place, duration: duration) }
    }

    /// 自动往回退之前的位置。重新放到这里之前，进度仍记这个，不会越退越靠前。
    private var heldPlace: Double?
    private var paused: (at: Date, place: Double)?

    private func finished() {
        let origin = trail.overshoot(at: duration, duration: duration)
        endBoost()
        stopSeeking()
        scrubOrigin = nil
        position = duration
        saveProgress()
        canRecord = false
        if let origin { returnPoint = origin }
        let stops = sleep?.mode == .endOfItem
        // 跳过头的不算播完，定时还留着。
        if stops, origin == nil { setSleep(nil) }
        let next = model.settings.autoPlayNext && !stops ? item.next : nil
        switch EndPolicy.step(jumped: origin != nil, hasNext: next != nil, floating: isFloating) {
        case .leave: exit()
        case .stay: stay()
        case .count: if let next { count(to: next) }
        case .next: if let next { play(next) }
        }
    }

    /// 停在最后一帧。
    private func stay() {
        countdownTask?.cancel()
        countdown = nil
        hasEnded = true
        isPlaying = false
        react(to: .paused)
    }

    private func count(to next: PlayItem) {
        panel = nil
        countdown = 8
        hide()
        countdownTask = Task {
            while let n = countdown, n > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                countdown = n - 1
            }
            if !Task.isCancelled, countdown == 0 { play(next) }
        }
    }

    // MARK: 片尾

    /// 片尾从第几秒开始，找不到就是 nil。
    @Published private(set) var ending: Double?
    /// 正在放片尾，后面还有一集。
    var isAtEnding: Bool { (hasEnded || ending.map { position >= $0 } == true) && item.next != nil && countdown == nil && failure == nil && !isLoading }
    private var endingTask: Task<Void, Never>?
    private static var endings: [String: Double?] = [:]

    /// 快放完时才去找，结果只记在内存里。
    private func findEnding() {
        guard endingTask == nil, item.next != nil, duration > 0, position / duration >= 0.8, let media else { return }
        let key = item.file.fingerprint, url = item.file.url(in: root), duration = duration
        endingTask = Task {
            var found = Self.endings[key]
            if found == nil {
                let scan = Task.detached(priority: .utility) { await EndingScan.find(file: url, media: media, duration: duration) }
                let result = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
                guard !Task.isCancelled else { return }
                found = .some(result)
                Self.endings[key] = .some(result)
                log.info("片尾 \(result ?? -1, format: .fixed(precision: 1))")
            }
            ending = found ?? nil
        }
    }

    // MARK: 操作

    func playNext() {
        guard let next = item.next else { return }
        leave(for: next)
    }

    func playPrevious() {
        guard let previous = item.previous else { return }
        leave(for: previous)
    }

    /// 从选集里挑了一集。
    func choose(_ next: PlayItem) {
        panel = nil
        guard next.id != item.id else { return }
        leave(for: next)
    }

    /// 换到另一集。不管从哪里换，这一集都只按看到的位置记，片尾是猜的，不能拿它当看完。
    private func leave(for next: PlayItem) {
        saveProgress()
        play(next)
    }

    /// 屏幕黑了，没人在看：停下，也不再自动往后放。
    private func rest() {
        if isLoading { startsPaused = true }
        if countdown != nil { stay() }
        cancelScrub()
        if isPlaying, canRecord { togglePlay(from: "睡眠") }
    }

    private func play(_ next: PlayItem) { resume(next, at: model.progress[next.id]?.position ?? 0) }

    func togglePlay(from source: String) {
        log.info("播放/暂停，来自\(source, privacy: .public)")
        if isOver {
            if item.next != nil { playNext() } else { returnToPrevious() }
            return
        }
        guard canRecord, scrubOrigin == nil else { return }
        if resumeAfterScrub {
            // 刚松手、还没落到准确位置时按了暂停。
            resumeAfterScrub = false
            isPlaying = false
            react(to: .paused)
            return
        }
        if isPlaying {
            player.pause()
            saveProgress()
            paused = (Date(), position)
            react(to: .paused)
        } else {
            unpause()
            react(to: .resumed)
        }
    }

    private func unpause() {
        // 停着的时候跳过、逐帧看过，就从看到的地方放。
        let rewind = paused.map { abs($0.place - position) < 0.5 ? ResumePolicy.rewind(afterPause: Date().timeIntervalSince($0.at)) : 0 } ?? 0
        paused = nil
        guard rewind > 0, !isSeeking, !awaitingExact else { player.play(); return }
        let place = position, trail = trail
        resumeAfterScrub = true
        isPlaying = true
        seek(to: place - rewind)
        // 这是我们自己退的，不算用户跳。
        self.trail = trail
        heldPlace = place
    }

    /// 点画面之前的样子。单击要立刻有反应，双击的第二下再把它退回去。
    private struct Still {
        var frame: Double
        var paused: (at: Date, place: Double)?
        var heldPlace: Double?
        var trail: JumpTrail
    }
    private var still: Still?

    func clickPicture() {
        still = nil
        if canRecord, !isPlaying, !isSeeking, !awaitingExact { still = Still(frame: player.currentTime().seconds, paused: paused, heldPlace: heldPlace, trail: trail) }
        togglePlay(from: "点击画面")
    }

    /// 双击不改变播放和暂停；本来停着的，回到原来那一帧。
    func takeBackClick() {
        guard let still, canRecord else { togglePlay(from: "点击画面"); return }
        self.still = nil
        resumeAfterScrub = false
        player.pause()
        isPlaying = false
        // 帧的起点换算成时间会差一点点，往后挪一丝才不会落到前一帧。
        seek(to: still.frame + 0.001)
        (paused, heldPlace, trail) = (still.paused, still.heldPlace, still.trail)
        react(to: .paused)
    }

    /// 连按时提示里的秒数会累加，例如“+30 秒”。
    private var skipped = 0.0
    private var skipStep = 0.0

    /// `repeating` 表示按住不放连着跳，先显示关键帧，停手后再补准。
    func skip(_ seconds: Double, repeating: Bool = false) {
        endBoost()
        if isOver, seconds < 0 { comeBack() }
        guard canRecord, scrubOrigin == nil else { return }
        if hint?.edge == nil || skipped * seconds < 0 || skipStep != abs(seconds) { skipped = 0 }
        skipStep = abs(seconds)
        if skipStep >= 60 { rememberPlace() }
        let before = position
        seek(to: before + seconds, exact: !repeating)
        skipped += position - before
        showOffset(skipped, forward: seconds > 0)
        react(to: .skipped)
    }

    /// 在前进或后退的那一侧显示挪了多少秒。
    func showOffset(_ seconds: Double, forward: Bool? = nil) {
        let forward = forward ?? (seconds >= 0), amount = Int(abs(seconds).rounded())
        let text = amount == 0 ? (position < 1 ? "已到开头" : position > duration - 2 ? "已到结尾" : "0 秒") : "\(forward ? "+" : "−")\(amount) 秒"
        show(Hint(symbol: forward ? "forward.fill" : "backward.fill", text: text, edge: forward ? .trailing : .leading))
    }

    /// 大跳之前的样子，按 ⌫ 回去，再按一次又回来。
    private var returnPoint: JumpTrail.Origin?
    private var lastJump = Date.distantPast

    private func rememberPlace(_ place: Double? = nil) {
        // 连着跳的几下算一次。
        if Date().timeIntervalSince(lastJump) > 2 { returnPoint = JumpTrail.Origin(place: place ?? position, record: model.progress[item.id]) }
        lastJump = Date()
    }

    func jump(toFraction fraction: Double) { jump(to: duration * fraction) }

    func jump(to seconds: Double) {
        endBoost()
        if isOver { comeBack() }
        guard canRecord, scrubOrigin == nil, duration > 0 else { return }
        rememberPlace()
        seek(to: seconds)
        react(to: .skipped)
    }

    func returnToPrevious() {
        guard let origin = returnPoint, canRecord || isOver, scrubOrigin == nil else { return }
        // 跳过去以后才变成“看完”的，一起撤回。
        if origin.record?.watched != true, model.progress[item.id]?.watched == true { putBack(origin) }
        if isOver {
            comeBack()
            returnPoint = nil
        } else { returnPoint = JumpTrail.Origin(place: position, record: model.progress[item.id]) }
        lastJump = .distantPast
        seek(to: origin.place)
        show(Hint(symbol: "arrow.uturn.backward", text: Format.clock(origin.place)))
        react(to: .skipped)
    }

    /// 一帧一帧地看，正在播放就先停下。
    func stepFrame(_ count: Int) {
        guard canRecord, scrubOrigin == nil, !isSeeking, !awaitingExact, let current = player.currentItem else { return }
        if isPlaying {
            endBoost()
            player.pause()
            saveProgress()
        }
        paused = nil
        if count < 0 ? current.canStepBackward : current.canStepForward { current.step(byCount: count) } else { seek(to: position + Double(count) / 24) }
        react(to: .paused)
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
    /// `origin` 是从哪里跳的，不写就是现在的位置。
    private func seek(to target: Double, exact: Bool = true, from origin: Double? = nil) {
        guard canRecord, duration > 0 else { return }
        let t = min(max(0, target), max(0, duration - 0.5))
        trail.jump(from: origin ?? scrubOrigin ?? position, to: t, duration: duration, record: model.progress[item.id])
        position = t
        heldPlace = nil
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

    /// 放弃还没落地的跳转。
    private func stopSeeking() {
        settleTask?.cancel()
        seekNumber += 1
        pendingSeek = nil
        isSeeking = false
        awaitingExact = false
        resumeAfterScrub = false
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
        remote.update()
    }

    // MARK: 拖动进度条

    /// 拖动时自己暂停了播放，落点后接着播。
    private var resumeAfterScrub = false

    /// 按下鼠标。`target` 为 nil 表示按在圆点上，先不动。
    func beginScrub(at target: Double?) {
        endBoost()
        if isOver { comeBack() }
        guard canRecord, duration > 0 else { return }
        scrubOrigin = position
        if let target { position = min(max(0, target), duration) }
        // 先留住控制栏，真的拖起来才让按钮和片名让开。
        hideTask?.cancel()
    }

    func scrub(to target: Double) {
        guard scrubOrigin != nil else { return }
        if isPlaying, !resumeAfterScrub {
            resumeAfterScrub = true
            player.pause()
        }
        react(to: .scrubbing)
        seek(to: target, exact: false)
    }

    /// 松手。`target` 为 nil 表示只在圆点上点了一下，位置不变。
    func endScrub(at target: Double?) {
        guard let origin = scrubOrigin else { return }
        scrubOrigin = nil
        if let target, abs(target - origin) > 10 { rememberPlace(origin) }
        // 从倒数状态点回来时，就算没拖动也要跳一次，才会接着播。
        if let target = target ?? (resumeAfterScrub ? origin : nil) { seek(to: target, from: origin) }
        react(to: .scrubEnded)
    }

    /// 拖动中按 Esc：回到拖动前的位置。
    private func cancelScrub() {
        guard let origin = scrubOrigin else { return }
        endScrub(at: origin)
    }

    /// 放到头以后往回拖或快退：不跳下一集，从那里接着放。
    private func comeBack() {
        countdownTask?.cancel()
        countdown = nil
        hasEnded = false
        canRecord = true
        resumeAfterScrub = true
        isPlaying = true
    }

    private func applyVolume() { player.volume = Float(VolumeCurve.output(forSlider: volume) * gain) }

    func changeVolume(by delta: Double) { setVolume(volume + delta) }

    func setVolume(_ value: Double, shows: Bool = true) {
        volume = (min(1, max(0, value)) * 100).rounded() / 100
        applyVolume()
        model.settings.volume = volume
        if shows { show(Hint(symbol: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", text: "\(Int((volume * 100).rounded()))%")) }
    }

    // MARK: 倍速

    static let speeds = [2, 1.5, 1.25, 1, 0.75, 0.5]
    var boostSpeed: Double { speed >= 2 ? 3 : 2 }

    func setSpeed(_ value: Double) {
        speed = value
        // play() 按 defaultRate 播放，之后暂停再继续也保持这个速度。
        player.defaultRate = Float(value)
        if player.rate != 0, !isBoosting { player.rate = Float(value) }
        remote.update()
    }

    func changeSpeed(by steps: Int) {
        let slowToFast = Array(Self.speeds.reversed())
        guard let i = slowToFast.firstIndex(of: speed) else { return }
        changeSpeed(to: slowToFast[min(max(0, i + steps), slowToFast.count - 1)])
    }

    func changeSpeed(to value: Double) {
        setSpeed(value)
        show(Hint(symbol: "gauge.with.dots.needle.67percent", text: "\(PlayerControls.speedText(value))x"))
    }

    /// 按住时临时加速。没在播放时不加速，返回 false。
    @discardableResult
    func beginBoost() -> Bool {
        guard canRecord, isPlaying, scrubOrigin == nil, !resumeAfterScrub, countdown == nil else { return false }
        isBoosting = true
        hide()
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

    // MARK: 画面大小

    /// 铺满窗口，裁掉放不下的边；只动画面，控件不动。
    @Published private(set) var fills = false

    func setFill(_ on: Bool) {
        guard on != fills else { return }
        fills = on
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.allowsImplicitAnimation = true
            surface.playerLayer.videoGravity = on ? .resizeAspectFill : .resizeAspect
        }
        show(Hint(symbol: on ? "rectangle.arrowtriangle.2.outward" : "rectangle.arrowtriangle.2.inward", text: on ? "铺满" : "完整"))
    }

    // MARK: 截图

    func takeFrame(toClipboard: Bool = false) {
        guard canRecord, let media else { return }
        let time = player.currentTime(), item = item
        var episode: String?
        if case .episode(_, let e) = item { episode = e.shortLabel }
        let name = FrameName.make(title: item.title, episode: episode, seconds: time.seconds)
        Task {
            guard let image = await FrameShot.image(of: media.asset, at: time) else { return show(Hint(symbol: "camera.fill", text: "没截到")) }
            if toClipboard {
                FrameShot.copy(image)
                show(Hint(symbol: "doc.on.clipboard.fill", text: "已拷贝"))
            } else if let file = await FrameShot.save(image, name: name, library: root, data: model.paths.root) {
                show(Hint(symbol: "camera.fill", text: "已存", file: file))
            } else { show(Hint(symbol: "camera.fill", text: "没存成")) }
        }
    }

    // MARK: 字幕和音轨

    func toggleSubtitles() {
        guard let now = tracks.toggleSubtitles() else { return }
        show(Hint(symbol: "captions.bubble.fill", text: now.title))
    }

    func nextAudio() {
        guard let now = tracks.nextAudio() else { return }
        show(Hint(symbol: "waveform", text: now.title))
    }

    // MARK: 声音

    var canBoostDialogue: Bool { sound.hasCenter }
    var boostsDialogue: Bool { model.settings.boostsDialogue }
    var evensLoudness: Bool { model.settings.evensLoudness }

    func toggleDialogue() {
        guard canBoostDialogue else { return }
        model.settings.boostsDialogue.toggle()
        applySound("waveform.and.person.filled", "对白增强", boostsDialogue)
    }

    func toggleEvened() {
        model.settings.evensLoudness.toggle()
        applySound("waveform.badge.minus", "降低响声", evensLoudness)
    }

    private func applySound(_ symbol: String, _ name: String, _ on: Bool) {
        sound.set(dialogue: boostsDialogue, evened: evensLoudness)
        show(Hint(symbol: symbol, text: on ? name : name + " 关"))
        objectWillChange.send()
    }

    func toggleFullScreen() { WindowControl.toggleFullScreen() }

    func exit() { if isFloating { endFloating() } else { model.closePlayer() } }

    // MARK: 键盘和鼠标，处理在 PlayerInput.swift

    var keys = HeldKeys()
    var clickToggles = false
    var lastClick = Date.distantPast
    var touch = TouchGesture()
    /// 选集里用上下键挑到的那一集。
    @Published var episodeCursor: String?
    var acceptsKeys: Bool { model.notice == nil && !isFloating }
    /// 正在放着一部片，没有别的东西等着处理。
    var canTouch: Bool { canRecord && scrubOrigin == nil && countdown == nil && !isFloating }

    /// 按 Esc 每次只退一层：先关面板，再放弃拖动，最后才退出播放。
    func stepBack() {
        if panel != nil { panel = nil } else if scrubOrigin != nil { cancelScrub() } else { exit() }
    }

    // MARK: 控制条显隐

    /// 鼠标停在控制条上时多留一会儿，但不会一直不消失。
    var pointerOverControls = false
    private var pointer: CGPoint?
    private var pointerAnchor: CGPoint?
    /// 进出全屏的动画会让画面在指针下面移动，这时不算指针在动。
    private var isResizing = false
    @Published private(set) var isFullScreen = WindowControl.isFullScreen

    /// 碰到桌子时指针也会动一两下，移开几点才算数。
    func pointerMoved(to point: CGPoint) {
        pointer = point
        guard let anchor = pointerAnchor, !isResizing else { pointerAnchor = point; return }
        guard hypot(point.x - anchor.x, point.y - anchor.y) > 4 else { return }
        pointerAnchor = point
        react(to: .pointerMoved)
    }

    func pointerLeft() {
        pointer = nil
        pointerAnchor = nil
        if chrome != .hidden { react(to: .pointerLeft) }
    }

    func showControls() { react(to: .pointerMoved) }

    func react(to event: ChromePolicy.Event) {
        // 按住加速时手会抖，不要因此弹出控制条挡画面。
        guard !isBoosting else { return }
        let next = ChromePolicy.respond(to: event, now: chrome, pointerOnControls: pointerOverControls)
        if next.chrome == .hidden, !staysOpen { hide(); return }
        if next.chrome == .full { timelineIsLow = false } else if chrome == .hidden { timelineIsLow = true }
        chrome = max(next.chrome, .timeline)
        hideTask?.cancel()
        guard let seconds = next.hideAfter else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, !staysOpen { hide() }
        }
    }

    private var staysOpen: Bool { scrubOrigin != nil || panel != nil || failure != nil || isLoading || isFloating }

    private func hide() {
        hideTask?.cancel()
        chrome = .hidden
        pointerOverControls = false
        pointerAnchor = pointer
        // 倒数时屏幕上有按钮要点。
        if countdown == nil { NSCursor.setHiddenUntilMouseMoves(true) }
    }

    private func watchFullScreen() {
        let center = NotificationCenter.default
        for (name, enters) in [(NSWindow.willEnterFullScreenNotification, true), (NSWindow.willExitFullScreenNotification, false)] {
            center.publisher(for: name).sink { [weak self] _ in
                self?.isResizing = true
                self?.isFullScreen = enters
            }.store(in: &observers)
        }
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            center.publisher(for: name).delay(for: .seconds(0.2), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.isResizing = false }.store(in: &observers)
        }
    }

    private func show(_ value: Hint) {
        hint = value
        hintTask?.cancel()
        hintTask = Task {
            try? await Task.sleep(for: .seconds(value.file == nil ? 0.9 : 2.5))
            if !Task.isCancelled { hint = nil }
        }
    }

    // MARK: 小窗

    private func connectSmallWindow() {
        smallWindow.opened = { [weak self] in
            guard let self, model.player === self else { return }
            log.info("进入小窗")
            panel = nil
            releaseKeys()
            cancelScrub()
            tracks.rendersInPlayer = true
            model.floating = self
            model.player = nil
            PlayerCommands.release()
        }
        smallWindow.returned = { [weak self] in
            guard let self else { return false }
            let isBack = moveToMainWindow()
            if isBack || sheetWatch != nil { WindowControl.bringForward() }
            return isBack
        }
        smallWindow.closed = { [weak self] in
            guard let self else { return }
            // 没有经过“返回”就收起来了，就是关掉。
            if isFloating { if sheetWatch == nil { endFloating() } } else if model.player === self, failure == nil { WindowControl.playerAppeared() }
        }
        smallWindow.failed = { [weak self] in self?.show(Hint(symbol: "pip.remove", text: "小窗打不开")) }
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in if let self, isFloating { saveProgress() } }.store(in: &observers)
    }

    func enterSmallWindow() {
        guard smallWindow.isPossible, canRecord, scrubOrigin == nil, countdown == nil else { return }
        smallWindow.start()
    }

    /// 回到播放页接着放。
    private func moveToMainWindow() -> Bool {
        guard isFloating, model.player == nil else { return false }
        guard !WindowControl.hasSheet else { returnAfterSheet(); return false }
        log.info("从小窗返回")
        tracks.rendersInPlayer = false
        model.floating = nil
        model.player = self
        react(to: .started)
        return true
    }

    private var sheetWatch: AnyCancellable?

    /// 正在写简介，换页会把写的字弄丢：先停下，等弹窗关了再回来接着放。
    private func returnAfterSheet() {
        guard sheetWatch == nil else { return }
        let wasPlaying = isPlaying
        if wasPlaying { togglePlay(from: "返回") }
        sheetWatch = NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification).receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, !WindowControl.hasSheet else { return }
            sheetWatch = nil
            if moveToMainWindow(), wasPlaying, !isPlaying, failure == nil { togglePlay(from: "返回") }
        }
    }

    private func leaveSmallWindow() {
        _ = moveToMainWindow()
        smallWindow.stop()
    }

    /// 关掉小窗：记进度，放开文件。
    func endFloating() {
        guard isFloating else { return }
        log.info("关掉小窗")
        model.floating = nil
        shutDown()
    }

    /// 开始放音乐时，小窗里的先停下。
    func pauseForMusic() { if isPlaying { togglePlay(from: "音乐") } }

    // MARK: 定时停止

    struct SleepTimer: Equatable {
        enum Mode: Hashable { case minutes(Int), endOfItem }
        var mode: Mode
        var deadline: Date?
    }

    private var sleepTask: Task<Void, Never>?
    /// 渐弱时从 1 降到 0，乘在音量上，不改用户设的音量。
    private(set) var gain = 1.0 { didSet { if gain != oldValue { applyVolume() } } }
    private static let fadeSeconds = 6.0

    func setSleep(_ mode: SleepTimer.Mode?) {
        sleepTask?.cancel()
        sleep = nil
        gain = 1
        guard let mode else { return }
        guard case .minutes(let n) = mode else { sleep = SleepTimer(mode: mode); return }
        stop(after: Double(n) * 60, mode: mode)
    }

    func stop(after seconds: Double, mode: SleepTimer.Mode) {
        let deadline = Date(timeIntervalSinceNow: seconds)
        sleep = SleepTimer(mode: mode, deadline: deadline)
        sleepTask = Task {
            // 电脑睡过一觉醒来也按钟点算。
            while case let left = deadline.timeIntervalSinceNow, left > 0 {
                try? await Task.sleep(for: .seconds(min(left, 5)))
                if Task.isCancelled { return }
            }
            await fadeOut()
        }
    }

    private func fadeOut() async {
        let start = Date(), current = item.id
        while isPlaying, !isLoading, item.id == current, countdown == nil, case let passed = Date().timeIntervalSince(start), passed < Self.fadeSeconds {
            gain = Self.eased(1 - passed / Self.fadeSeconds)
            try? await Task.sleep(for: .milliseconds(40))
            if Task.isCancelled { return }
        }
        log.info("定时停止")
        sleep = nil
        if countdown != nil { exit(); return }
        // 正好在换集：下一集载入后停在开头，不再放起来。
        if isLoading { startsPaused = true }
        endBoost()
        // 正拖着进度条或刚松手时也停得下来。
        resumeAfterScrub = false
        player.pause()
        isPlaying = false
        saveProgress()
        react(to: .paused)
        // 等声音真的停了再把音量还原，不然会冒出一声。
        try? await Task.sleep(for: .milliseconds(300))
        if !Task.isCancelled { gain = 1 }
    }

    /// 选了“播完这集”时，最后几秒渐弱。
    private func fadeTowardsEnd() {
        guard sleep?.mode == .endOfItem, duration > 0 else { return }
        gain = Self.eased(min(1, max(0, (duration - position) / Self.fadeSeconds)))
    }

    /// 人耳对音量的感觉不是线性的，平方以后听着才均匀。
    private static func eased(_ x: Double) -> Double { x * x }

    // MARK: 收尾

    func shutDown() {
        saveProgress()
        canRecord = false
        preview.asset = nil
        tracks.reset()
        smallWindow.stop()
        releaseKeys()
        remote.end()
        PlayerCommands.release()
        [loadTask, countdownTask, hideTask, hintTask, settleTask, sleepTask, endingTask].forEach { $0?.cancel() }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        itemObservers = []
        observers = []
        sheetWatch = nil
        // 关掉文件，硬盘才能正常推出。
        player.replaceCurrentItem(with: nil)
        surface.playerLayer.player = nil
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
    static var isFullScreen: Bool { window.map(isFullScreen) ?? false }
    /// 主窗口上开着弹窗，例如正在写简介。
    static var hasSheet: Bool { window?.attachedSheet != nil }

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

    /// 从小窗返回时，窗口可能被挡住或收进了程序坞。
    static func bringForward() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func playerDisappeared() {
        guard enteredByPlayer, let window, isFullScreen(window) else { return }
        enteredByPlayer = false
        window.toggleFullScreen(nil)
    }
}

extension PlayItem {
    var previous: PlayItem? {
        guard case .episode(let s, let e) = self else { return nil }
        return s.episode(before: e).map { .episode(s, $0) }
    }

    /// 同一部剧的每一集共用一份选择。
    var collectionID: String {
        switch self {
        case .movie(let m): return m.id
        case .episode(let s, _): return s.id
        }
    }
}
