import Foundation

/// 找片尾从哪里开始：正片结束时通常黑一下，同时没有声音。
public enum EndingPick {
    /// 从哪里开始找：最后 12%，而且不超过 8 分钟，片尾不会更长。
    public static func searchStart(duration: Double) -> Double { max(duration * 0.88, duration - 480) }

    /// 一段声音每 `step` 秒的平均音量（dB）。返回可能藏着片尾开头的安静段，最靠后的在前。
    public static func quietStretches(levels: [Float], step: Double, start: Double, quieterThan limit: Float = -42, atLeast minimum: Double = 1) -> [ClosedRange<Double>] {
        var found: [ClosedRange<Double>] = []
        var begin: Int?
        for i in 0...levels.count {
            if i < levels.count, levels[i] < limit {
                begin = begin ?? i
            } else if let b = begin {
                if Double(i - b) * step >= minimum - 0.001 { found.append(start + Double(b) * step ... start + Double(i) * step) }
                begin = nil
            }
        }
        return found.reversed()
    }

    /// 安静段里抽哪几帧来看黑不黑，从前往后；太靠近结尾的不要。
    public static func samples(in stretch: ClosedRange<Double>, duration: Double, beforeEnd margin: Double = 30) -> [Double] {
        let length = stretch.upperBound - stretch.lowerBound, count = min(12, max(2, Int(length / 0.4)))
        return (0..<count).map { stretch.lowerBound + (Double($0) + 0.5) * length / Double(count) }.filter { duration - $0 > margin }
    }

    /// 一帧缩小后的灰度。允许一点噪点，但有字就不算黑。
    public static func isBlack(_ luma: [UInt8]) -> Bool {
        guard !luma.isEmpty else { return false }
        let mean = luma.reduce(0) { $0 + Int($1) } / luma.count
        return mean < 10 && luma.filter { $0 > 48 }.count * 200 < luma.count
    }
}
