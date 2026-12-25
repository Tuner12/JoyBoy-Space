import AVFoundation
import Foundation

/// 打开片库文件的唯一入口。标签正常的文件直接交给系统；`hev1` 文件走进程内的改标读取。
public final class MediaAsset: @unchecked Sendable {
    public let asset: AVURLAsset
    // AVAssetResourceLoader 只弱引用它的 delegate，这里负责留住。
    private let loader: PatchedFileLoader?

    public init(url: URL) throws {
        let patches = try HEVCTagPatch.find(in: url)
        if patches.isEmpty {
            asset = AVURLAsset(url: url)
            loader = nil
        } else {
            let loader = try PatchedFileLoader(url: url, patches: patches)
            // 自定义协议名，系统不认识，于是把所有读取请求都交给 loader；不经过网络。
            asset = AVURLAsset(url: URL(string: "localcinema-file://media/item.\(url.pathExtension.lowercased())")!)
            asset.resourceLoader.setDelegate(loader, queue: loader.requestQueue)
            self.loader = loader
        }
    }
}

final class PatchedFileLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    let requestQueue = DispatchQueue(label: "LocalCinema.loader.requests")
    private let readQueue = DispatchQueue(label: "LocalCinema.loader.read", qos: .userInitiated, attributes: .concurrent)
    private let descriptor: Int32
    private let size: Int64
    private let patches: [HEVCTagPatch.Replacement]
    private let contentType: String

    init(url: URL, patches: [HEVCTagPatch.Replacement]) throws {
        descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        var info = stat()
        fstat(descriptor, &info)
        size = Int64(info.st_size)
        self.patches = patches
        contentType = url.pathExtension.lowercased() == "mov" ? AVFileType.mov.rawValue : AVFileType.mp4.rawValue
    }

    deinit { close(descriptor) }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let info = request.contentInformationRequest {
            info.contentType = contentType
            info.contentLength = size
            info.isByteRangeAccessSupported = true
        }
        guard let data = request.dataRequest else { request.finishLoading(); return true }
        readQueue.async { [self] in
            var offset = data.requestedOffset
            let end = data.requestsAllDataToEndOfResource ? size : min(size, offset + Int64(data.requestedLength))
            while offset < end, !request.isCancelled {
                let count = Int(min(1 << 20, end - offset))
                var chunk = Data(count: count)
                let got = chunk.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress!, count, offset) }
                guard got > 0 else {
                    // 硬盘被拔掉时会走到这里，播放器会收到错误并显示提示。
                    if !request.isCancelled { request.finishLoading(with: NSError(domain: NSPOSIXErrorDomain, code: Int(got < 0 ? errno : EIO))) }
                    return
                }
                if got < count { chunk = chunk.prefix(got) }
                HEVCTagPatch.apply(patches, to: &chunk, chunkOffset: offset)
                data.respond(with: chunk)
                offset += Int64(got)
            }
            if !request.isCancelled { request.finishLoading() }
        }
        return true
    }
}

/// 从文件本身读出来的片源信息，例如 “4K · HEVC · 5.1”。
public struct MediaInfo: Codable, Equatable, Sendable {
    public var duration: Double
    public var width: Int
    public var height: Int
    public var videoCodec: String
    public var audioChannels: Int
    public var isHDR: Bool

    public var resolutionLabel: String? {
        // 按宽度判断，宽银幕电影上下裁掉后高度会偏小。
        switch max(width, height * 16 / 9) {
        case 3200...: return "4K"
        case 1800..<3200: return "1080p"
        case 1200..<1800: return "720p"
        case 1..<1200: return "标清"
        default: return nil
        }
    }

    public var audioLabel: String? {
        switch audioChannels {
        case 8: return "7.1 声道"
        case 6: return "5.1 声道"
        case 2: return "立体声"
        case 1: return "单声道"
        default: return nil
        }
    }

    public static func load(from url: URL) async throws -> MediaInfo {
        let media = try MediaAsset(url: url)
        let (duration, tracks) = try await media.asset.load(.duration, .tracks)
        var info = MediaInfo(duration: duration.seconds, width: 0, height: 0, videoCodec: "", audioChannels: 0, isHDR: false)
        if let video = tracks.first(where: { $0.mediaType == .video }) {
            let (size, formats, traits) = try await video.load(.naturalSize, .formatDescriptions, .mediaCharacteristics)
            info.width = Int(size.width)
            info.height = Int(size.height)
            info.isHDR = traits.contains(.containsHDRVideo)
            if let f = formats.first { info.videoCodec = codecName(CMFormatDescriptionGetMediaSubType(f)) }
        }
        if let audio = tracks.first(where: { $0.mediaType == .audio }), let f = try await audio.load(.formatDescriptions).first,
           let basic = CMAudioFormatDescriptionGetStreamBasicDescription(f) {
            info.audioChannels = Int(basic.pointee.mChannelsPerFrame)
        }
        withExtendedLifetime(media) {}
        return info
    }

    private static func codecName(_ code: FourCharCode) -> String {
        switch code {
        case kCMVideoCodecType_HEVC, 0x6865_7631 /* hev1 */: return "HEVC"
        case kCMVideoCodecType_H264, 0x6176_6333 /* avc3 */: return "H.264"
        case kCMVideoCodecType_AV1: return "AV1"
        case kCMVideoCodecType_DolbyVisionHEVC: return "杜比视界"
        default:
            let bytes = [24, 16, 8, 0].map { UInt8(code >> $0 & 0xFF) }
            return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces).uppercased()
        }
    }
}
