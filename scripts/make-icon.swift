// 把方图裁成 macOS 圆角图标。用法：swift make-icon.swift 图片 输出目录.iconset
import AppKit
import SwiftUI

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
    let shape = RoundedRectangle(cornerRadius: 216, style: .continuous).path(in: plate).cgPath
    c.addPath(shape); c.clip()
    c.draw(source, in: plate)
    return c.makeImage()!
}

// 不放 16 和 32 像素：macOS 26 会给这么小的位图套一圈灰框，缺了它就从大图缩小。
for base in [128, 256, 512] {
    for scale in [1, 2] {
        let rep = NSBitmapImageRep(cgImage: draw(base * scale))
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
    }
}
