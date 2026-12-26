import Foundation

/// 跳转之后有没有真的接着看。跳过去没看几秒就到头或走开的，不算看到了那里。
public struct JumpTrail: Equatable, Sendable {
    /// 落地后接着看满这么多秒，才算是有意跳过去的。
    public static let settle = 10.0
    /// 两下之间看了不到这么多秒，算连着跳的一次。
    private static let glance = 2.0

    /// 跳之前的样子。
    public struct Origin: Equatable, Sendable {
        public var place: Double
        public var record: WatchProgress?
        public init(place: Double, record: WatchProgress?) {
            self.place = place
            self.record = record
        }
    }

    private var origin: Origin?
    private var landing = 0.0

    public init() {}

    /// 连着跳的几下，出发的地方是第一下之前。已经跳过头了，再从片尾跳也不能把那里当出发的地方。
    public mutating func jump(from place: Double, to target: Double, duration: Double, record: WatchProgress?) {
        if place - landing >= Self.glance, overshoot(at: place, duration: duration) == nil { origin = nil }
        origin = origin ?? Origin(place: place, record: record)
        landing = target
    }

    /// 播放中不断报来的位置。一下子差了好几秒，是在小窗里用系统的按钮跳的，没经过我们。
    public mutating func played(from old: Double, to position: Double, duration: Double, record: WatchProgress?) {
        if abs(position - old) > 5 { jump(from: old, to: position, duration: duration, record: record) }
        if origin != nil, position - landing >= Self.settle { origin = nil }
    }

    /// 现在停在“看完”的地方，却是刚跳过来的：返回跳之前的样子。出发时就已经在片尾的不算。
    public func overshoot(at position: Double, duration: Double) -> Origin? {
        guard let origin, duration > 0, position / duration >= WatchPolicy.watchedFraction, origin.place / duration < WatchPolicy.watchedFraction else { return nil }
        return origin
    }
}

/// 放到头之后做什么。
public enum EndPolicy {
    public enum Step: Equatable, Sendable {
        /// 退出播放。
        case leave
        /// 停在最后一帧，等用户决定。
        case stay
        /// 倒数几秒再放下一集。
        case count
        /// 马上放下一集。
        case next
    }

    /// `jumped` 表示是跳过头才到这里的，`floating` 是在小窗里，看不到倒数。
    public static func step(jumped: Bool, hasNext: Bool, floating: Bool) -> Step {
        guard hasNext else { return jumped ? .stay : .leave }
        guard floating else { return .count }
        return jumped ? .stay : .next
    }
}
