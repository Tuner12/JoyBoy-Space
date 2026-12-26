/// 一次双指滑动想做什么：上下是音量，左右是进度。方向定了以后，这次滑动里不再改。
public struct ScrollIntent: Sendable {
    public enum Change: Equatable, Sendable {
        case none
        /// 音量变化，单位是百分点。
        case volume(Int)
        /// 从滑动开始算起，一共挪了多少秒。
        case seek(Double)
    }

    private enum Axis { case vertical, horizontal }
    private var axis: Axis?
    private var x = 0.0
    private var y = 0.0
    private var volumeGiven = 0
    private var seconds = 0.0

    public init() {}

    /// 参数是手指这一下往右、往上走了多少。
    public mutating func move(right: Double, up: Double) -> Change {
        if axis == nil {
            x += right
            y += up
            guard abs(x) + abs(y) >= 12 else { return .none }
            // 横着滑要求更严：调音量时手指难免歪一点，不能变成拖进度。
            if abs(x) >= abs(y) * 2 {
                guard abs(x) >= 24 else { return .none }
                axis = .horizontal
            } else { axis = .vertical }
            (x, y) = (0, 0)
            return .none
        }
        if axis == .vertical {
            y += up
            // 一次滑动最多改 40%，手重时不会一下到头。
            let wanted = max(-40, min(40, Int(y / 8)))
            defer { volumeGiven = wanted }
            return wanted == volumeGiven ? .none : .volume(wanted - volumeGiven)
        }
        guard right != 0 else { return .none }
        // 滑得慢时再细一半。
        seconds += right * (abs(right) < 2 ? 0.1 : 0.2)
        return .seek(seconds)
    }
}
