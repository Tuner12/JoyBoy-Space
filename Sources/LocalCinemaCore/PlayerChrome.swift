/// 盖在画面上的控件露出多少。
public enum PlayerChrome: Int, Comparable, Sendable {
    case hidden
    /// 只有一行时间线，不碰字幕。
    case timeline
    case full

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// 什么时候露出控件、多久后收起。
public enum ChromePolicy {
    public enum Event: Sendable {
        case started, pointerMoved, pointerLeft
        /// 键盘、媒体键或点画面暂停。
        case paused
        case resumed, skipped, scrubbing, scrubEnded
    }

    public struct Response: Equatable, Sendable {
        public var chrome: PlayerChrome
        /// 多少秒后收起，nil 表示先不收。
        public var hideAfter: Double?
    }

    public static func respond(to event: Event, now: PlayerChrome, pointerOnControls: Bool) -> Response {
        /// 指针停在控制栏上，多半正要按什么，多留一会儿。
        func after(_ seconds: Double) -> Double { pointerOnControls ? 6 : seconds }
        switch event {
        case .started, .pointerMoved: return Response(chrome: .full, hideAfter: after(2.5))
        case .pointerLeft: return Response(chrome: now, hideAfter: 0.8)
        case .paused: return Response(chrome: max(now, .timeline), hideAfter: after(1.5))
        case .resumed: return pointerOnControls ? Response(chrome: now, hideAfter: 6) : Response(chrome: .hidden, hideAfter: nil)
        case .skipped: return Response(chrome: max(now, .timeline), hideAfter: after(1.2))
        case .scrubbing: return Response(chrome: .timeline, hideAfter: nil)
        case .scrubEnded: return now == .full ? Response(chrome: .full, hideAfter: after(2.5)) : Response(chrome: .timeline, hideAfter: 1)
        }
    }
}
