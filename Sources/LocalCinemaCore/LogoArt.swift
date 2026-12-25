import CoreGraphics
import Foundation

/// 片名艺术字压在深色剧照上用。裁掉四周的空白；本来是黑的、深的，就提亮到看得清，颜色倾向不变。
public enum LogoArt {
    public static func prepare(_ image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)

        var minX = w, maxX = -1, minY = h, maxY = -1
        var solid = 0, bright = 0, total = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4, a = Double(px[i + 3]) / 255
                if a < 0.08 { continue }
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                if a < 0.6 { continue }
                let l = luma(Double(px[i]) / 255 / a, Double(px[i + 1]) / 255 / a, Double(px[i + 2]) / 255 / a)
                solid += 1; total += l
                if l > 0.5 { bright += 1 }
            }
        }
        guard maxX >= minX, solid > 0 else { return image }

        // 亮的部分够多，说明字本身看得清（深色只是描边或底），不动它。
        if total / Double(solid) < 0.42, Double(bright) / Double(solid) < 0.3 {
            for i in stride(from: 0, to: w * h * 4, by: 4) where px[i + 3] > 0 {
                let a = Double(px[i + 3]) / 255
                let (r, g, b) = brighten(min(1, Double(px[i]) / 255 / a), min(1, Double(px[i + 1]) / 255 / a), min(1, Double(px[i + 2]) / 255 / a))
                px[i] = UInt8(r * a * 255); px[i + 1] = UInt8(g * a * 255); px[i + 2] = UInt8(b * a * 255)
            }
        }
        let box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        return ctx.makeImage()?.cropping(to: box) ?? image
    }

    private static func luma(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.299 * r + 0.587 * g + 0.114 * b }

    /// 黑和灰翻成白，有颜色的保持色相、调到最亮再兑一点白。
    private static func brighten(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let top = max(r, g, b), chroma = top - min(r, g, b), l = luma(r, g, b)
        let gray = max(l, 1 - l * 0.6)
        guard top > 0.001 else { return (1, 1, 1) }
        let t = min(1, max(0, (chroma - 0.10) / 0.18)), colorful = t * t * (3 - 2 * t)
        func mix(_ c: Double) -> Double {
            let vivid = c / top
            return gray * (1 - colorful) + (vivid + (1 - vivid) * 0.28) * colorful
        }
        return (mix(r), mix(g), mix(b))
    }
}
