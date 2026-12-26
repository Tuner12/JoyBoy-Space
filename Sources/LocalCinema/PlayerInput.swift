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
        case .confirm: if countdown != nil { playNext() }
        case .next: playNext()
        case .previous: playPrevious()
        case .speedStep(let n): changeSpeed(by: n)
        case .normalSpeed: changeSpeed(to: 1)
        case .jump(let fraction): jump(toFraction: fraction)
        case .returnToPrevious: returnToPrevious()
        case .toggleSubtitles: toggleSubtitles()
        case .nextAudio: nextAudio()
        case .toggleEpisodes: if case .episode = item, countdown == nil { panel = panel == .episodes ? nil : .episodes }
        case .smallWindow: enterSmallWindow()
        case .screenshot, .toggleFill, .toggleDialogue, .ignored: break
        }
    }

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
        if count == 1 {
            // 列表开着时，点画面只是把它收起来。
            clickToggles = panel == nil
            if clickToggles { togglePlay(from: "点击画面") } else { panel = nil }
        } else if count == 2 {
            // 双击的第一下已经切换过暂停，第二下切回来，再进出全屏。
            if clickToggles { togglePlay(from: "点击画面") }
            toggleFullScreen()
        }
    }
    func surfaceHeld() -> Bool { beginBoost() }
    func surfaceReleased() { endBoost() }
}
