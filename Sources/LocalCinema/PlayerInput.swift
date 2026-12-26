import AppKit
import LocalCinemaCore

/// 正按着不放的键。
struct HeldKeys {
    /// → 或 L：点一下快进，按住是倍速，要等松手或满 0.35 秒才知道是哪一种。
    var boost: UInt16?
    var boostTask: Task<Void, Never>?
    /// 按住会重复的键。
    var step: UInt16?
    var stepTask: Task<Void, Never>?

    static let threshold = Duration.milliseconds(350)

    mutating func releaseStep() {
        stepTask?.cancel()
        (step, stepTask) = (nil, nil)
    }
    mutating func releaseBoost() {
        boostTask?.cancel()
        (boost, boostTask) = (nil, nil)
    }
}

/// 正在进行的双指滑动和捏合。
struct TouchGesture {
    var scroll: ScrollIntent?
    /// 开始横滑时的位置和滑到的位置。
    var origin: Double?
    var target = 0.0
    var lastScroll = Date.distantPast
    var magnified = 0.0
    var didZoom = false
}

// MARK: 键盘

extension PlayerController {
    /// 返回 true 表示已经处理，不再往下传。
    func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        if event.type == .flagsChanged {
            // 按着 ⌘ 时系统不送松手的消息。
            if !flags.isDisjoint(with: [.command, .control]) { releaseKeys() }
            return false
        }
        if event.type == .keyUp { return release(event.keyCode) }
        // 选文件夹之类的窗口有自己的按键。
        guard event.window === surface.window else {
            PlayerCommands.standAside()
            return false
        }
        // 在小窗里播放时，按键归片库。
        guard acceptsKeys, flags.isDisjoint(with: [.command, .control]),
              let action = PlayerKeymap.action(keyCode: event.keyCode, shift: flags.contains(.shift), option: flags.contains(.option)) else { return false }
        // 按住时自己计时，不受系统“按键重复”设置的影响。
        if !event.isARepeat { perform(action, key: event.keyCode) }
        return true
    }

    private func perform(_ action: PlayerAction, key: UInt16) {
        if panel == .episodes, moveInEpisodes(action) { return }
        switch action {
        case .togglePlay: togglePlay(from: "键盘")
        case .forwardOrBoost:
            keys.releaseBoost()
            keys.boost = key
            keys.boostTask = Task {
                try? await Task.sleep(for: HeldKeys.threshold)
                if !Task.isCancelled { beginBoost() }
            }
        case .skip(let seconds, let interval): hold(key, every: interval) { [weak self] in self?.skip(seconds, repeating: $0) }
        case .volume(let delta, let interval): hold(key, every: interval) { [weak self] _ in self?.changeVolume(by: delta) }
        case .frame(let count, let interval): hold(key, every: interval) { [weak self] _ in self?.stepFrame(count) }
        case .toggleMute: toggleMute()
        case .toggleFullScreen: toggleFullScreen()
        case .back: stepBack()
        case .confirm: if countdown != nil || isAtEnding { playNext() }
        case .next: playNext()
        case .previous: playPrevious()
        case .speedStep(let n): changeSpeed(by: n)
        case .normalSpeed: changeSpeed(to: 1)
        case .jump(let fraction): jump(toFraction: fraction)
        case .returnToPrevious: returnToPrevious()
        case .toggleSubtitles: toggleSubtitles()
        case .nextAudio: nextAudio()
        case .toggleEpisodes: toggleEpisodes()
        case .smallWindow: enterSmallWindow()
        case .toggleFill: setFill(!fills)
        case .toggleDialogue: toggleDialogue()
        case .screenshot(let toClipboard): takeFrame(toClipboard: toClipboard)
        case .ignored: break
        }
    }

    func toggleEpisodes() { if case .episode = item, countdown == nil { panel = panel == .episodes ? nil : .episodes } }

    /// 立刻做一次，按住 0.35 秒后连着做。`step` 的参数表示是不是连着做的。
    private func hold(_ key: UInt16, every interval: Double, _ step: @escaping @MainActor (Bool) -> Void) {
        keys.releaseStep()
        keys.step = key
        step(false)
        keys.stepTask = Task {
            try? await Task.sleep(for: HeldKeys.threshold)
            while !Task.isCancelled {
                step(true)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func release(_ key: UInt16) -> Bool {
        if keys.step == key { keys.releaseStep(); return true }
        guard keys.boost == key else { return false }
        keys.releaseBoost()
        if isBoosting { endBoost() } else { skip(10) }
        return true
    }

    func releaseKeys() {
        keys.releaseStep()
        keys.releaseBoost()
        endBoost()
    }

    /// 选集开着时，上下键挑、回车播放。返回 false 表示这个键照常处理。
    private func moveInEpisodes(_ action: PlayerAction) -> Bool {
        guard case .episode(let series, let current) = item else { return false }
        let order = series.watchOrder
        let index = order.firstIndex { $0.id == episodeCursor ?? current.id }
        switch action {
        case .volume(let delta, _):
            guard let index, case let next = index + (delta > 0 ? -1 : 1), order.indices.contains(next) else { return true }
            episodeCursor = order[next].id
        case .confirm: if let index { choose(.episode(series, order[index])) }
        default: return false
        }
        return true
    }
}

// MARK: 鼠标

extension PlayerController: SurfaceInput {
    func surfaceClicked(_ count: Int) {
        lastClick = Date()
        if count == 1 {
            // 列表开着时，点画面只是把它收起来。
            clickToggles = panel == nil
            if clickToggles { clickPicture() } else { panel = nil }
        } else if count == 2 {
            // 双击的第一下已经切换过暂停，第二下切回来，再进出全屏。
            if clickToggles { takeBackClick() }
            toggleFullScreen()
        }
    }
    func surfaceHeld() -> Bool { beginBoost() }
    func surfaceReleased() { endBoost() }
    func surfaceRightClicked() { if canTouch || panel != nil { panel = panel == .more ? nil : .more } }

    // MARK: 触控板

    private var canScroll: Bool { canTouch && panel == nil && !isBoosting && !pointerOverControls && Date().timeIntervalSince(lastClick) > 0.3 }

    func surfaceScrolled(_ event: NSEvent) {
        // 抬手后的惯性不算。
        guard event.momentumPhase.isEmpty else { return }
        // 换算成手指往哪走，和系统的“自然滚动”设置无关。
        let natural = event.isDirectionInvertedFromDevice
        let right = natural ? event.scrollingDeltaX : -event.scrollingDeltaX, up = natural ? -event.scrollingDeltaY : event.scrollingDeltaY
        if event.phase.isEmpty, !event.hasPreciseScrollingDeltas {
            // 鼠标滚轮，一格 2%。
            if up != 0, canScroll { changeVolume(by: up > 0 ? 0.02 : -0.02) }
            return
        }
        // 有的鼠标给的位移很细，却不说什么时候开始和结束，停一会儿就当成新的一次。
        if event.phase.contains(.began) || event.phase.isEmpty && Date().timeIntervalSince(touch.lastScroll) > 0.3 {
            endScrollScrub()
            touch.scroll = canScroll ? ScrollIntent() : nil
        }
        touch.lastScroll = Date()
        switch touch.scroll?.move(right: right, up: up) {
        case .volume(let points): changeVolume(by: Double(points) / 100)
        case .seek(let seconds) where !event.phase.isEmpty: scrollScrub(by: seconds)
        default: break
        }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
            endScrollScrub()
            touch.scroll = nil
        }
    }

    private func scrollScrub(by seconds: Double) {
        if touch.origin == nil {
            touch.origin = position
            beginScrub(at: nil)
        }
        // 滑到一半按 Esc 放弃以后，抬手之前的都不算。
        guard let origin = touch.origin, scrubOrigin != nil else { return }
        touch.target = min(max(0, origin + seconds), max(0, duration - 1))
        scrub(to: touch.target)
        showOffset(touch.target - origin)
    }

    private func endScrollScrub() {
        if touch.origin != nil, scrubOrigin != nil { endScrub(at: touch.target) }
        touch.origin = nil
    }

    func surfaceMagnified(_ event: NSEvent) {
        if event.phase.contains(.began) { (touch.magnified, touch.didZoom) = (0, false) }
        touch.magnified += event.magnification
        guard !touch.didZoom, abs(touch.magnified) > 0.15, canTouch else { return }
        touch.didZoom = true
        setFill(touch.magnified > 0)
    }
}
