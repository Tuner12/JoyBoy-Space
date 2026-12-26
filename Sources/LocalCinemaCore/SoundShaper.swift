import Foundation

/// 对白增强和降低响声的算法。在音频线程里跑，处理时不分配内存。
///
/// - 对白增强：中置声道 +5 dB，其他声道 −3 dB。
/// - 降低响声：超过 −24 dBFS 的按 2.5:1 往下压，再整体补 +6 dB，轻的地方就提上来了。
///
/// 两样只要开着一样，最后都限到 −1 dBFS 以内，不会破音。
public final class SoundShaper {
    public static let ceiling: Float = 0.891 // −1 dBFS
    private static let centerGain: Float = 1.778, otherGain: Float = 0.708
    private static let threshold: Float = -24, ratio: Float = 2.5, makeup: Float = 6

    private let channels: Int
    private let center: Int?
    private let attack: Float, release: Float, glide: Float, recover: Float

    private var envelope: Float = 0
    private var limiter: Float = 1
    /// 开关时慢慢过去，不会“啪”一声。
    private var centerNow: Float = 1, otherNow: Float = 1, evenNow: Float = 0

    public init(sampleRate: Double, channels: Int, center: Int?) {
        self.channels = channels
        self.center = center
        func coefficient(_ seconds: Double) -> Float { Float(1 - exp(-1 / (seconds * sampleRate))) }
        attack = coefficient(0.01)
        release = coefficient(0.25)
        glide = coefficient(0.03)
        recover = coefficient(0.1)
    }

    /// 跳转之后从头开始量。
    public func reset() { (envelope, limiter) = (0, 1) }

    /// `samples` 里每个声道一个指针；声道交错存放时各指向自己的第一个样本，`stride` 是声道数。
    public func process(_ samples: UnsafePointer<UnsafeMutablePointer<Float>>, stride: Int, count: Int, dialogue: Bool, evened: Bool) {
        let boosts = dialogue && center != nil
        let centerGoal: Float = boosts ? Self.centerGain : 1, otherGoal: Float = boosts ? Self.otherGain : 1, evenGoal: Float = evened ? 1 : 0
        let isNeutral = abs(centerNow - 1) < 0.001 && abs(otherNow - 1) < 0.001 && evenNow < 0.001
        if !boosts, !evened, isNeutral {
            (centerNow, otherNow, evenNow, limiter) = (1, 1, 0, 1)
            return
        }
        for i in 0..<count {
            let at = i * stride
            centerNow += (centerGoal - centerNow) * glide
            otherNow += (otherGoal - otherNow) * glide
            evenNow += (evenGoal - evenNow) * glide

            var peak: Float = 0
            for c in 0..<channels {
                let value = samples[c][at] * (c == center ? centerNow : otherNow)
                samples[c][at] = value
                peak = max(peak, abs(value))
            }
            envelope += (peak - envelope) * (peak > envelope ? attack : release)

            var gain: Float = 1
            if evenNow > 0.0005 {
                let over = max(0, 20 * log10f(max(envelope, 1e-6)) - Self.threshold)
                gain = powf(10, evenNow * (Self.makeup - over * (1 - 1 / Self.ratio)) / 20)
            }
            let loudest = peak * gain
            limiter += (1 - limiter) * recover
            if loudest * limiter > Self.ceiling { limiter = Self.ceiling / loudest }
            let total = gain * limiter
            for c in 0..<channels { samples[c][at] *= total }
        }
    }
}
