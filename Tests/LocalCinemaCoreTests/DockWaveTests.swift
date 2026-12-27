@testable import LocalCinemaCore
import XCTest

final class DockWaveTests: XCTestCase {
    private let card = 150.0, pitch = 170.0, view = 1320.0

    private func row(_ wave: DockWave, start: Double, count: Int = 30) -> [(left: Double, right: Double, scale: Double)] {
        let ends = start...(start + Double(count) * pitch - 20)
        return (0..<count).map { i in
            let left = start + Double(i) * pitch, p = wave.place(left: left, width: card, row: ends, in: view)
            return (left + p.shift, left + p.shift + card * p.scale, p.scale)
        }
    }

    func testRestsAtItsOwnPlace() {
        for c in row(DockWave(center: 400, peak: 0.34, reach: 330), start: 56).enumerated() {
            XCTAssertEqual(c.element.left, 56 + Double(c.offset) * pitch)
            XCTAssertEqual(c.element.scale, 1)
        }
    }

    func testNeverOverlapsAndPeaksUnderThePointer() {
        for start in [56.0, -40, -700, -3000] {
            for x in stride(from: 60.0, through: 1260, by: 7) {
                let cards = row(DockWave(center: x, strength: 1, peak: 0.34, reach: 330), start: start)
                for (a, b) in zip(cards, cards.dropFirst()) { XCTAssertGreaterThan(b.left - a.right, 19.9) }
                let biggest = cards.max { $0.scale < $1.scale }!
                // 鼠标下面的，或者紧挨着的那张最大。
                XCTAssertTrue(biggest.left - 28 < x && x < biggest.right + 28, "\(start) \(x) \(biggest)")
                XCTAssertGreaterThan(biggest.scale, 1.24)
                XCTAssertLessThan(biggest.scale, 1.34)
            }
        }
    }

    func testStaysPutUnderThePointer() {
        // 不在头尾时，鼠标下面还是原来那张的原来那个位置。
        for x in stride(from: 200.0, through: 1100, by: 13) {
            let start = -1700.0, i = Int((x - start) / pitch), rest = start + Double(i) * pitch
            guard x < rest + card else { continue }
            let now = row(DockWave(center: x, strength: 1, peak: 0.34, reach: 330), start: start)[i]
            XCTAssertTrue(now.left <= x && x <= now.right)
        }
    }

    func testEndsStayInsideTheWindow() {
        for x in stride(from: 60.0, through: 1260, by: 11) {
            let wave = DockWave(center: x, strength: 1, peak: 0.34, reach: 330)
            XCTAssertGreaterThan(row(wave, start: 56)[0].left, 15.5)
            XCTAssertLessThan(row(wave, start: view - 56 - 30 * pitch + 20)[29].right, view - 15.5)
        }
    }

    func testMovesSmoothlyWhileScrolling() {
        // 滑动或移动一点点，海报也只动一点点，不会跳。
        let wave = DockWave(center: 500, strength: 1, peak: 0.34, reach: 330)
        for start in stride(from: 80.0, to: -400, by: -1) {
            for (a, b) in zip(row(wave, start: start), row(wave, start: start - 1)) {
                XCTAssertLessThan(abs(a.left - b.left), 1.5)
                XCTAssertLessThan(abs(a.scale - b.scale), 0.01)
            }
        }
    }
}
