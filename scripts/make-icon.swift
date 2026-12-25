// 把自己的图片裁成 macOS 圆角图标。用法：swift make-icon.swift 图片 输出目录.iconset
import AppKit

guard let picture = NSImage(contentsOfFile: CommandLine.arguments[1]), var source = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("✗ 打不开图片 \(CommandLine.arguments[1])"); exit(1)
}
// 不是正方形就取中间一块，不拉伸。
let side = min(source.width, source.height)
source = source.cropping(to: CGRect(x: (source.width - side) / 2, y: (source.height - side) / 2, width: side, height: side))!
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func draw(_ px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    c.interpolationQuality = .high
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.addPath(shape); c.clip()
    c.draw(source, in: plate)
    // 边缘一圈淡淡的高光，深色背景上也能看出轮廓。
    c.addPath(shape); c.setStrokeColor(CGColor(srgbRed: 1, green: 0.93, blue: 0.82, alpha: 0.28)); c.setLineWidth(8); c.strokePath()
    return c.makeImage()!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let rep = NSBitmapImageRep(cgImage: draw(base * scale))
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
    }
}
