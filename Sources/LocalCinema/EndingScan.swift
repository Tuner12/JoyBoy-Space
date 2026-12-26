import Accelerate
import AVFoundation
import LocalCinemaCore

/// 只读本机这个文件，找出片尾从第几秒开始。
enum EndingScan {
    /// 只看最后这么多，片尾不会更长。
    private static let tail = 0.12
    private static let step = 0.1

    /// `file` 用来读声音，`media` 用来取画面：改标读取的文件没法直接交给 AVAssetReader，好在声音不需要改标。
    static func find(file: URL, media: MediaAsset, duration: Double) async -> Double? {
        guard duration > 300 else { return nil }
        let start = duration * (1 - tail)
        guard let levels = await levels(of: file, from: start, duration: duration) else { return nil }
        let generator = AVAssetImageGenerator(asset: media.asset)
        generator.maximumSize = CGSize(width: 128, height: 128)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        // 每段只取第一个黑的时刻，按钮就在画面刚黑下来时出现。
        for spot in EndingPick.quietStretches(levels: levels, step: step, start: start).flatMap({ EndingPick.samples(in: $0, duration: duration) }).prefix(80) {
            guard !Task.isCancelled else { return nil }
            if let frame = try? await generator.image(at: CMTime(seconds: spot, preferredTimescale: 600)).image, EndingPick.isBlack(luma(frame)) { return spot }
        }
        return nil
    }

    /// 每 0.1 秒的平均音量，各声道一起算。
    private static func levels(of file: URL, from start: Double, duration: Double) async -> [Float]? {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                                                                            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: .positiveInfinity)
        guard reader.startReading() else { return nil }
        defer { reader.cancelReading() }

        let cells = Int((duration - start) / step)
        var energy = [Float](repeating: 0, count: cells + 2), amount = energy
        while let buffer = output.copyNextSampleBuffer() {
            if Task.isCancelled { return nil }
            guard let format = CMSampleBufferGetFormatDescription(buffer).flatMap({ CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }), let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let channels = Int(format.mChannelsPerFrame), window = Int(format.mSampleRate * step) * channels
            let offset = CMSampleBufferGetPresentationTimeStamp(buffer).seconds - start
            var length = 0
            var bytes: UnsafeMutablePointer<CChar>?
            guard window > 0, CMBlockBufferIsRangeContiguous(block, atOffset: 0, length: 0), CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &bytes) == noErr, let bytes else { continue }
            bytes.withMemoryRebound(to: Float.self, capacity: length / 4) { samples in
                let total = length / 4
                // 一块通常只有几十毫秒，按块首落进哪一格算就够准。
                for from in stride(from: 0, to: total, by: window) {
                    var sum: Float = 0
                    let n = min(window, total - from)
                    vDSP_svesq(samples + from, 1, &sum, vDSP_Length(n))
                    let i = Int((offset + Double(from / channels) / format.mSampleRate) / step)
                    if energy.indices.contains(i) { (energy[i], amount[i]) = (energy[i] + sum, amount[i] + Float(n)) }
                }
            }
        }
        guard reader.status == .completed else { return nil }
        return (0..<cells).map { 10 * log10(max(energy[$0] / max(1, amount[$0]), 1e-12)) }
    }

    private static func luma(_ image: CGImage) -> [UInt8] {
        let w = 64, h = 36
        var gray = [UInt8](repeating: 255, count: w * h)
        guard let context = CGContext(data: &gray, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return gray
    }
}
