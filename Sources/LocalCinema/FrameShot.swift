import AppKit
import AVFoundation
import ImageIO
import LocalCinemaCore
import UniformTypeIdentifiers

/// 把当前这一帧按原始分辨率存下来，不带控件。
enum FrameShot {
    /// 换了数据文件夹时存在那里面。
    static var folder: URL {
        if let test = ProcessInfo.processInfo.environment["LOCALCINEMA_DATA_DIR"] { return URL(fileURLWithPath: test).appendingPathComponent("frames", isDirectory: true) }
        return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("JoyBoy Space", isDirectory: true)
    }

    static func image(of asset: AVAsset, at time: CMTime) async -> CGImage? {
        let g = AVAssetImageGenerator(asset: asset)
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        return try? await g.image(at: time).image
    }

    static func save(_ image: CGImage, name: String) async -> URL? {
        await Task.detached(priority: .userInitiated) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = FrameName.free(name, in: folder)
            guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(file, image, nil)
            return CGImageDestinationFinalize(file) ? url : nil
        }.value
    }

    @MainActor static func copy(_ image: CGImage) {
        let board = NSPasteboard.general
        board.clearContents()
        board.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
    }
}
