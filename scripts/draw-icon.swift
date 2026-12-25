// 用代码画的原创草帽图标。
// 出整套图标：swift draw-icon.swift 方案编号 输出目录.iconset
// 出一张大图：swift draw-icon.swift 方案编号 输出.png [像素]
import AppKit

let style = CommandLine.arguments[1]
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}
func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)! }

let red = rgb(0xD7263D), darkRed = rgb(0x9E1328), straw = rgb(0xFFD56B), strawLight = rgb(0xFFE9A8), strawDark = rgb(0xE59A2B), cream = rgb(0xFFF6E0), ink = rgb(0x2A1420)

/// 圆角三角形，顶点按给定的点走。
func roundedPolygon(_ points: [CGPoint], radius: CGFloat) -> CGPath {
    let path = CGMutablePath(), n = points.count
    let start = CGPoint(x: (points[n - 1].x + points[0].x) / 2, y: (points[n - 1].y + points[0].y) / 2)
    path.move(to: start)
    for i in 0..<n { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % n], radius: radius) }
    path.closeSubpath()
    return path
}
/// 播放三角，(x, y) 是外接圆圆心，看起来刚好居中。
func play(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, corner: CGFloat) -> CGPath {
    roundedPolygon([CGPoint(x: x + r, y: y), CGPoint(x: x - r * 0.58, y: y - r * 0.92), CGPoint(x: x - r * 0.58, y: y + r * 0.92)], radius: corner)
}

/// 一个设计单位等于多少像素。阴影不跟随坐标缩放，要自己乘。
nonisolated(unsafe) var unit: CGFloat = 1

extension CGContext {
    func shadow(_ dy: CGFloat, _ blur: CGFloat, _ color: CGColor) { setShadow(offset: CGSize(width: 0, height: dy * unit), blur: blur * unit, color: color) }
    func fill(_ path: CGPath, _ color: CGColor) { addPath(path); setFillColor(color); fillPath() }
    func clipped(_ path: CGPath, _ body: () -> Void) { saveGState(); addPath(path); clip(); body(); restoreGState() }
    func linear(_ g: CGGradient, _ a: CGPoint, _ b: CGPoint) { drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
    func radial(_ g: CGGradient, _ c: CGPoint, _ r: CGFloat) { drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: .drawsAfterEndLocation) }

    /// 从一点向四周散开的光芒。
    func rays(_ center: CGPoint, count: Int, color: CGColor, turn: CGFloat = 0) {
        setFillColor(color)
        for i in 0..<count {
            let a = CGFloat(i) / CGFloat(count) * 2 * .pi + turn, half = .pi / CGFloat(count) / 2
            move(to: center)
            addLine(to: CGPoint(x: center.x + cos(a - half) * 1200, y: center.y + sin(a - half) * 1200))
            addLine(to: CGPoint(x: center.x + cos(a + half) * 1200, y: center.y + sin(a + half) * 1200))
            fillPath()
        }
    }

    /// 咧开的大笑：上边微弯，下边深弯，嘴角上翘。
    func grin(_ x: CGFloat, _ y: CGFloat, width w: CGFloat, height h: CGFloat, detail: Bool, outline: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x - w / 2, y: y))
        path.addQuadCurve(to: CGPoint(x: x + w / 2, y: y), control: CGPoint(x: x, y: y - h * 0.42))
        path.addCurve(to: CGPoint(x: x - w / 2, y: y), control1: CGPoint(x: x + w * 0.36, y: y - h * 1.36), control2: CGPoint(x: x - w * 0.36, y: y - h * 1.36))
        path.closeSubpath()
        setLineJoin(.round)
        addPath(path); setStrokeColor(ink); setLineWidth(outline * 2); strokePath()
        fill(path, rgb(0xFFFFFF))
        guard detail else { return }
        clipped(path) {
            setStrokeColor(rgb(0x2A1420, 0.55)); setLineWidth(outline * 0.42)
            for i in -3...3 {
                let px = x + CGFloat(i) * w / 8
                move(to: CGPoint(x: px, y: y)); addLine(to: CGPoint(x: px * 0.94 + x * 0.06, y: y - h * 1.4)); strokePath()
            }
        }
    }

    /// 正面看的草帽，原点在帽檐中心，帽檐半宽 330。
    func hat(at p: CGPoint, scale: CGFloat, turn: CGFloat, detail: Bool) {
        saveGState()
        translateBy(x: p.x, y: p.y); rotate(by: turn); scaleBy(x: scale, y: scale)
        let brim = CGMutablePath()
        brim.move(to: CGPoint(x: -345, y: -8))
        brim.addCurve(to: CGPoint(x: 345, y: -8), control1: CGPoint(x: -210, y: 100), control2: CGPoint(x: 210, y: 100))
        brim.addCurve(to: CGPoint(x: -345, y: -8), control1: CGPoint(x: 250, y: -112), control2: CGPoint(x: -250, y: -112))
        brim.closeSubpath()
        shadow(-14 * scale, 34 * scale, rgb(0x2A0A10, 0.55))
        setLineJoin(.round)
        addPath(brim); setFillColor(straw); setStrokeColor(straw); setLineWidth(22); drawPath(using: .fillStroke)
        setShadow(offset: .zero, blur: 0, color: nil)
        let brimShape = brim.copy(strokingWithWidth: 22, lineCap: .round, lineJoin: .round, miterLimit: 1).union(brim)
        clipped(brimShape) {
            linear(gradient([strawDark, straw, strawLight]), CGPoint(x: 0, y: -100), CGPoint(x: 0, y: 70))
            guard detail else { return }
            setStrokeColor(rgb(0xB96A14, 0.42)); setLineWidth(6)
            for i in 1...4 {
                let k = 1 - CGFloat(i) * 0.09
                strokeEllipse(in: CGRect(x: -350 * k, y: -8 - 84 * k, width: 700 * k, height: 164 * k))
            }
        }
        let crown = CGMutablePath()
        crown.move(to: CGPoint(x: -212, y: 14))
        crown.addCurve(to: CGPoint(x: 0, y: 292), control1: CGPoint(x: -206, y: 188), control2: CGPoint(x: -132, y: 292))
        crown.addCurve(to: CGPoint(x: 212, y: 14), control1: CGPoint(x: 132, y: 292), control2: CGPoint(x: 206, y: 188))
        crown.addCurve(to: CGPoint(x: -212, y: 14), control1: CGPoint(x: 150, y: -50), control2: CGPoint(x: -150, y: -50))
        crown.closeSubpath()
        clipped(crown) {
            radial(gradient([strawLight, straw, strawDark], [0, 0.45, 1]), CGPoint(x: -60, y: 210), 330)
            if detail {
                setStrokeColor(rgb(0xB96A14, 0.38)); setLineWidth(6)
                for i in 0..<5 { let y = 128 + CGFloat(i) * 36; move(to: CGPoint(x: -230, y: y + 34)); addQuadCurve(to: CGPoint(x: 230, y: y + 34), control: CGPoint(x: 0, y: y - 34)); strokePath() }
            }
            // 红帽带
            let band = CGMutablePath()
            band.move(to: CGPoint(x: -240, y: 112)); band.addQuadCurve(to: CGPoint(x: 240, y: 112), control: CGPoint(x: 0, y: 46))
            band.addLine(to: CGPoint(x: 240, y: -80)); band.addLine(to: CGPoint(x: -240, y: -80)); band.closeSubpath()
            clipped(band) { linear(gradient([darkRed, red, red]), CGPoint(x: 0, y: -40), CGPoint(x: 0, y: 100)) }
        }
        restoreGState()
    }
}

/// 方案一：俯视的草帽就是一颗播放键。
func topView(_ c: CGContext, detail: Bool) {
    c.linear(gradient([rgb(0x2B0718), rgb(0x86203A)]), CGPoint(x: 512, y: 100), CGPoint(x: 512, y: 924))
    let o = CGPoint(x: 512, y: 512)
    c.rays(o, count: 14, color: rgb(0xFFC04D, detail ? 0.20 : 0.12), turn: 0.11)
    func disc(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2), transform: nil) }
    c.saveGState(); c.shadow(-16, 44, rgb(0x14020A, 0.6)); c.fill(disc(344), straw); c.restoreGState()
    c.clipped(disc(344)) {
        c.radial(gradient([strawLight, straw, strawDark], [0.5, 0.78, 1]), o, 350)
        guard detail else { return }
        c.setStrokeColor(rgb(0xB96A14, 0.40)); c.setLineWidth(5)
        for r in stride(from: CGFloat(262), to: 340, by: 20) { c.addPath(disc(r)); c.strokePath() }
        // 编织的短纹
        for ring in 0..<4 {
            let r0 = 262 + CGFloat(ring) * 20
            for i in 0..<72 {
                let a = (CGFloat(i) + (ring % 2 == 0 ? 0 : 0.5)) / 72 * 2 * .pi
                c.move(to: CGPoint(x: o.x + cos(a) * r0, y: o.y + sin(a) * r0)); c.addLine(to: CGPoint(x: o.x + cos(a + 0.03) * (r0 + 20), y: o.y + sin(a + 0.03) * (r0 + 20)))
            }
            c.setLineWidth(3); c.strokePath()
        }
    }
    c.clipped(disc(detail ? 244 : 262)) { c.linear(gradient([darkRed, red]), CGPoint(x: 512, y: 270), CGPoint(x: 512, y: 740)) }
    c.saveGState(); c.shadow(-8, 22, rgb(0x4A0610, 0.55)); c.fill(disc(188), straw); c.restoreGState()
    c.clipped(disc(188)) { c.radial(gradient([rgb(0xFFF2C6), straw]), CGPoint(x: 470, y: 570), 270) }
    c.fill(play(530, detail ? 540 : 512, detail ? 96 : 128, corner: 18), ink)
    if detail {   // 播放键下面一道笑
        c.setStrokeColor(ink); c.setLineWidth(22); c.setLineCap(.round)
        c.move(to: CGPoint(x: 416, y: 446)); c.addQuadCurve(to: CGPoint(x: 608, y: 446), control: CGPoint(x: 512, y: 350)); c.strokePath()
    }
}

/// 方案二：戴草帽的太阳在大笑，鼻子是播放键。
func sunFace(_ c: CGContext, detail: Bool) {
    c.linear(gradient([rgb(0xB3123A), rgb(0xF0532D), rgb(0xFF9A3C)]), CGPoint(x: 512, y: 100), CGPoint(x: 512, y: 924))
    let o = CGPoint(x: 512, y: detail ? 418 : 420)
    c.rays(o, count: 16, color: rgb(0xFFE08A, 0.34), turn: 0.1)
    let r: CGFloat = detail ? 268 : 290
    let face = CGPath(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2), transform: nil)
    c.saveGState(); c.shadow(0, 70, rgb(0xFFF0B0, 0.75)); c.fill(face, cream); c.restoreGState()
    c.clipped(face) { c.radial(gradient([rgb(0xFFFFFF), cream, rgb(0xFFE0A0)], [0, 0.6, 1]), CGPoint(x: 480, y: 500), 340) }
    c.fill(play(520, detail ? 436 : 440, detail ? 70 : 92, corner: 14), ink)
    c.grin(512, detail ? 362 : 346, width: detail ? 372 : 420, height: detail ? 126 : 140, detail: detail, outline: detail ? 13 : 24)
    c.hat(at: CGPoint(x: 512, y: detail ? 604 : 612), scale: detail ? 0.98 : 1.06, turn: 0.06, detail: detail)
}

/// 方案三：播放键自己戴着草帽在笑。
func playFace(_ c: CGContext, detail: Bool) {
    c.linear(gradient([rgb(0x071A33), rgb(0x0E3B66), rgb(0x1C6C93)]), CGPoint(x: 300, y: 100), CGPoint(x: 720, y: 924))
    c.rays(CGPoint(x: 512, y: 470), count: 14, color: rgb(0xFFD98A, detail ? 0.15 : 0.08), turn: 0.05)
    let body = roundedPolygon([CGPoint(x: 900, y: 432), CGPoint(x: 306, y: 118), CGPoint(x: 306, y: 746)], radius: 74)
    c.saveGState(); c.shadow(-14, 40, rgb(0x020A16, 0.6)); c.fill(body, cream); c.restoreGState()
    c.clipped(body) { c.linear(gradient([rgb(0xC4122F), rgb(0xF0412F), rgb(0xFF7A3D)]), CGPoint(x: 400, y: 150), CGPoint(x: 480, y: 680)) }
    c.grin(detail ? 484 : 480, detail ? 442 : 446, width: detail ? 300 : 330, height: detail ? 118 : 138, detail: detail, outline: detail ? 12 : (unit < 0.02 ? 8 : 22))
    c.hat(at: CGPoint(x: detail ? 452 : 446, y: 612), scale: detail ? 0.86 : 0.92, turn: 0.18, detail: detail)
}

func draw(_ px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    unit = CGFloat(px) / 1024
    c.scaleBy(x: unit, y: unit)
    // 系统图标四周留边；16 和 32 像素时画满一点。
    let detail = px >= 64
    if !detail { c.translateBy(x: 512, y: 512); c.scaleBy(x: 1.1, y: 1.1); c.translateBy(x: -512, y: -512) }
    let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.addPath(shape); c.clip()
    switch style {
    case "1": topView(c, detail: detail)
    case "3": playFace(c, detail: detail)
    default: sunFace(c, detail: detail)
    }
    c.addPath(shape); c.setStrokeColor(rgb(0xFFF0D0, 0.22)); c.setLineWidth(8); c.strokePath()
    return c.makeImage()!
}
func save(_ px: Int, _ url: URL) throws { try NSBitmapImageRep(cgImage: draw(px)).representation(using: .png, properties: [:])!.write(to: url) }

if output.pathExtension == "iconset" {
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] { try save(base * scale, output.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png")) }
    }
} else {
    try save(CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3])! : 1024, output)
}
