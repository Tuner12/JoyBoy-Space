/// 播放时按键能做的事。
public enum PlayerAction: Equatable, Sendable {
    case togglePlay
    /// 点一下快进 10 秒，按住是倍速。
    case forwardOrBoost
    /// 按住时每隔多少秒再来一次。
    case skip(Double, every: Double)
    case volume(Double, every: Double)
    case frame(Int, every: Double)
    case toggleMute, toggleFullScreen
    case back, confirm
    case next, previous
    case speedStep(Int), normalSpeed
    case jump(toFraction: Double)
    case returnToPrevious
    case screenshot(toClipboard: Bool)
    case toggleFill, toggleDialogue, toggleSubtitles, nextAudio, toggleEpisodes, smallWindow
    /// 没有用到的字母和数字：吞掉，免得系统响提示音。
    case ignored

    /// 按住时重复的间隔；nil 表示按住不重复。
    public var repeatInterval: Double? {
        switch self {
        case .skip(_, let t), .volume(_, let t), .frame(_, let t): return t
        default: return nil
        }
    }
}

/// 键位。按物理按键认，中文输入法开着也一样。
/// 不按修饰键是常用步长，⌥ 更细，⇧ 更大。
public enum PlayerKeymap {
    public static func action(keyCode: UInt16, shift: Bool = false, option: Bool = false) -> PlayerAction? {
        switch keyCode {
        case 49, 40: return .togglePlay // 空格 K
        case 123: return shift ? .skip(-60, every: 0.25) : option ? .skip(-3, every: 0.15) : .skip(-10, every: 0.1) // ←
        case 124: return shift ? .skip(60, every: 0.25) : option ? .skip(3, every: 0.15) : .forwardOrBoost // →
        case 38: return .skip(-10, every: 0.1) // J
        case 37: return .forwardOrBoost // L
        case 126: return option ? .volume(0.01, every: 0.05) : .volume(0.05, every: 0.1) // ↑
        case 125: return option ? .volume(-0.01, every: 0.05) : .volume(-0.05, every: 0.1) // ↓
        case 46: return .toggleMute // M
        case 3: return .toggleFullScreen // F
        case 53: return .back // Esc
        case 36, 76: return .confirm // 回车
        case 45: return .next // N
        case 35: return shift ? .previous : .smallWindow // P
        case 34: return .smallWindow // I
        case 33: return .speedStep(-1) // [
        case 30: return .speedStep(1) // ]
        case 42: return .normalSpeed // \
        case 43: return .frame(-1, every: 0.1) // ,
        case 47: return .frame(1, every: 0.1) // .
        case 51: return .returnToPrevious // ⌫
        case 1: return .screenshot(toClipboard: shift) // S
        case 6: return .toggleFill // Z
        case 2: return .toggleDialogue // D
        case 8: return .toggleSubtitles // C
        case 0: return .nextAudio // A
        case 14: return .toggleEpisodes // E
        default:
            if let digit = digits[keyCode] { return .jump(toFraction: Double(digit) / 10) }
            return others.contains(keyCode) ? .ignored : nil
        }
    }

    /// 主键盘和小键盘的数字。
    private static let digits: [UInt16: Int] = [29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
                                                82: 0, 83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9]
    /// B G H O Q R T U V W X Y - = ; ' / `
    private static let others: Set<UInt16> = [11, 5, 4, 31, 12, 15, 17, 32, 9, 13, 7, 16, 27, 24, 41, 39, 44, 50]
}
