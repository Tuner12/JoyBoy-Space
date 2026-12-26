import XCTest
@testable import LocalCinemaCore

final class SoundShaperTests: XCTestCase {
    private let rate = 48_000.0

    /// 每个声道一个正弦波，返回处理后最后一秒各声道的峰值。
    private func run(_ amplitudes: [Float], center: Int?, dialogue: Bool = false, evened: Bool = false, seconds: Double = 3, interleaved: Bool = false) -> [Float] {
        let n = Int(rate * seconds), channels = amplitudes.count
        var data = [Float](repeating: 0, count: n * channels)
        func index(_ c: Int, _ i: Int) -> Int { interleaved ? i * channels + c : c * n + i }
        for c in 0..<channels { for i in 0..<n { data[index(c, i)] = amplitudes[c] * sinf(Float(i) * 0.05 * Float(c + 1)) } }
        let shaper = SoundShaper(sampleRate: rate, channels: channels, center: center)
        data.withUnsafeMutableBufferPointer { b in
            // 分成小块送进去，和真正播放时一样。
            for start in stride(from: 0, to: n, by: 1024) {
                let pointers = (0..<channels).map { b.baseAddress! + index($0, start) }
                shaper.process(pointers, stride: interleaved ? channels : 1, count: min(1024, n - start), dialogue: dialogue, evened: evened)
            }
        }
        return (0..<channels).map { c in (n - Int(rate)..<n).map { abs(data[index(c, $0)]) }.max()! }
    }
    private func dB(_ x: Float) -> Float { 20 * log10f(x) }

    func testOffLeavesTheSoundAlone() {
        assertClose(run([0.9, 0.5], center: nil), [0.9, 0.5], accuracy: 0.001)
    }

    func testDialogueLiftsTheCentreAndLowersTheRest() {
        for interleaved in [false, true] {
            let out = run([0.1, 0.1, 0.1], center: 0, dialogue: true, interleaved: interleaved)
            XCTAssertEqual(dB(out[0]), -15, accuracy: 0.2)
            XCTAssertEqual(dB(out[1]), -23, accuracy: 0.2)
            XCTAssertEqual(dB(out[2]), -23, accuracy: 0.2)
        }
    }

    func testDialogueNeedsACentreChannel() {
        assertClose(run([0.95, 0.3], center: nil, dialogue: true), [0.95, 0.3], accuracy: 0.001)
    }

    func testEveningNarrowsTheRange() {
        let quiet = run([0.01], center: nil, evened: true)[0], loud = run([0.9], center: nil, evened: true)[0]
        XCTAssertEqual(dB(quiet), -34, accuracy: 0.3)
        XCTAssertLessThan(dB(loud), -6)
        XCTAssertLessThan(dB(loud) - dB(quiet), 30) // 原来差 39
    }

    func testNeverGoesAboveTheCeiling() {
        for (dialogue, evened) in [(true, false), (false, true), (true, true)] {
            for peak in run([1, 1, 1, 1, 1, 1], center: 0, dialogue: dialogue, evened: evened) { XCTAssertLessThanOrEqual(peak, SoundShaper.ceiling + 0.0001) }
        }
    }

    func testCeilingHoldsWhenALoudSoundStartsSuddenly() {
        let shaper = SoundShaper(sampleRate: rate, channels: 1, center: nil)
        var data = [Float](repeating: 0.001, count: 4800) + (0..<4800).map { sinf(Float($0) * 0.3) }
        data.withUnsafeMutableBufferPointer { b in
            let p = [b.baseAddress!]
            shaper.process(p, stride: 1, count: b.count, dialogue: false, evened: true)
        }
        XCTAssertLessThanOrEqual(data.map(abs).max()!, SoundShaper.ceiling + 0.0001)
    }

    private func assertClose(_ a: [Float], _ b: [Float], accuracy: Float, line: UInt = #line) {
        XCTAssertTrue(a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= accuracy }, "\(a) \(b)", line: line)
    }
}
