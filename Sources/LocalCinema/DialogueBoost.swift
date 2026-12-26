import AVFoundation
import LocalCinemaCore
import MediaToolbox

/// 对白增强和降低响声。两样都没开过时不往播放里挂任何东西，声音和原来完全一样；
/// 挂上以后再关只改开关，不会断一下声。
@MainActor
final class DialogueBoost {
    /// 音频线程随时来读的两个开关。
    fileprivate final class Switches: @unchecked Sendable {
        var dialogue = false
        var evened = false
    }

    /// 立体声没有单独的对白声道，增强不了。
    private(set) var hasCenter = false
    private let switches = Switches()
    private weak var item: AVPlayerItem?
    private var tracks: [(track: AVAssetTrack, center: Int?)] = []

    /// 换片时调用，在开始播放之前。
    func prepare(_ item: AVPlayerItem) async {
        self.item = item
        var found: [(AVAssetTrack, Int?)] = []
        for track in (try? await item.asset.loadTracks(withMediaType: .audio)) ?? [] {
            found.append((track, (try? await track.load(.formatDescriptions).first).flatMap(Self.center)))
        }
        guard self.item === item else { return }
        tracks = found
        hasCenter = found.contains { $0.1 != nil }
        attachIfNeeded()
    }

    func set(dialogue: Bool, evened: Bool) {
        (switches.dialogue, switches.evened) = (dialogue, evened)
        attachIfNeeded()
    }

    private func attachIfNeeded() {
        guard switches.dialogue && hasCenter || switches.evened, let item, item.audioMix == nil else { return }
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { track, center in
            let p = AVMutableAudioMixInputParameters(track: track)
            p.audioTapProcessor = Tap.make(switches: switches, center: center)
            return p
        }
        item.audioMix = mix
    }

    /// 中置在第几个声道，按文件自己标的来，不同编码顺序不一样。
    private static func center(of format: CMFormatDescription) -> Int? {
        var size = 0
        guard let layout = CMAudioFormatDescriptionGetChannelLayout(format, sizeOut: &size) else { return nil }
        switch layout.pointee.mChannelLayoutTag {
        case kAudioChannelLayoutTag_UseChannelDescriptions: return index(in: layout)
        case kAudioChannelLayoutTag_UseChannelBitmap: return expanded(kAudioFormatProperty_ChannelLayoutForBitmap, layout.pointee.mChannelBitmap.rawValue)
        case let tag: return expanded(kAudioFormatProperty_ChannelLayoutForTag, tag)
        }
    }

    private static func expanded(_ property: AudioFormatPropertyID, _ value: UInt32) -> Int? {
        var value = value, size: UInt32 = 0
        guard AudioFormatGetPropertyInfo(property, 4, &value, &size) == noErr, size > 0 else { return nil }
        let memory = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioChannelLayout>.alignment)
        defer { memory.deallocate() }
        guard AudioFormatGetProperty(property, 4, &value, &size, memory) == noErr else { return nil }
        return index(in: UnsafePointer(memory.assumingMemoryBound(to: AudioChannelLayout.self)))
    }

    private static func index(in layout: UnsafePointer<AudioChannelLayout>) -> Int? {
        let count = Int(layout.pointee.mNumberChannelDescriptions)
        guard count > 2, let offset = MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions) else { return nil }
        let labels = UnsafeRawPointer(layout).advanced(by: offset).assumingMemoryBound(to: AudioChannelDescription.self)
        return (0..<count).first { labels[$0].mChannelLabel == kAudioChannelLabel_Center }
    }
}

/// 挂在一条音轨上的处理节点。除了建立和销毁，都在音频线程里。
private final class Tap {
    private let switches: DialogueBoost.Switches
    private let center: Int?
    private var shaper: SoundShaper?
    private var channels: UnsafeMutableBufferPointer<UnsafeMutablePointer<Float>>?
    private var isInterleaved = false

    private init(switches: DialogueBoost.Switches, center: Int?) {
        self.switches = switches
        self.center = center
    }

    deinit { channels?.deallocate() }

    static func make(switches: DialogueBoost.Switches, center: Int?) -> MTAudioProcessingTap? {
        let me = Unmanaged.passRetained(Tap(switches: switches, center: center))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: me.toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<Tap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in Tap.of(tap).prepare(format.pointee) },
            unprepare: { tap in Tap.of(tap).shaper = nil },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                Tap.of(tap).process(UnsafeMutableAudioBufferListPointer(buffers), count: framesOut.pointee, restarts: flagsOut.pointee & kMTAudioProcessingTapFlag_StartOfStream != 0)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr else { me.release(); return nil }
        return tap
    }

    private static func of(_ tap: MTAudioProcessingTap) -> Tap { Unmanaged<Tap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue() }

    private func prepare(_ format: AudioStreamBasicDescription) {
        let count = Int(format.mChannelsPerFrame)
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32, count > 0 else { return }
        isInterleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        channels?.deallocate()
        channels = .allocate(capacity: count)
        shaper = SoundShaper(sampleRate: format.mSampleRate, channels: count, center: center.flatMap { $0 < count ? $0 : nil })
    }

    private func process(_ buffers: UnsafeMutableAudioBufferListPointer, count: CMItemCount, restarts: Bool) {
        guard let shaper, let channels, let first = buffers.first?.mData else { return }
        if restarts { shaper.reset() }
        for i in channels.indices {
            if isInterleaved { channels[i] = first.assumingMemoryBound(to: Float.self) + i } else {
                guard i < buffers.count, let data = buffers[i].mData else { return }
                channels[i] = data.assumingMemoryBound(to: Float.self)
            }
        }
        shaper.process(UnsafePointer(channels.baseAddress!), stride: isInterleaved ? channels.count : 1, count: count, dialogue: switches.dialogue, evened: switches.evened)
    }
}
