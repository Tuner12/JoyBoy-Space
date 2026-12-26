import Foundation

/// 停下又接着看时往回退几秒，好想起刚才演到哪。
public enum ResumePolicy {
    /// 暂停后继续。随手停一下的不退。
    public static func rewind(afterPause seconds: TimeInterval) -> Double {
        switch seconds {
        case ..<15: return 0
        case ..<300: return 2
        default: return 5
        }
    }

    /// 退出后再打开。`away` 是离上次看隔了多久。
    public static func rewind(afterLeaving away: TimeInterval) -> Double { away >= 12 * 3600 ? 10 : 5 }
}
