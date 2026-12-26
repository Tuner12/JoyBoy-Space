import AVFoundation
import Combine
import LocalCinemaCore
import SwiftUI

/// 当前这一集能选的字幕和音轨，以及此刻该显示的字幕。
/// 内嵌字幕也由这里画，和外挂字幕一个样子，控件出现时一起让开。
@MainActor
final class PlayerTracks: NSObject, ObservableObject {
    @Published private(set) var audios: [TrackOption] = []
    /// 不含“关”。
    @Published private(set) var subtitles: [TrackOption] = []
    @Published private(set) var audio: TrackOption?
    @Published private(set) var subtitle = TrackOption.off
    @Published private(set) var cues: [SubtitleCue] = []

    var isEmpty: Bool { subtitles.isEmpty && audios.count < 2 }

    /// 小窗里只有系统画得出字幕。
    var rendersInPlayer = false { didSet { output?.suppressesPlayerRendering = !rendersInPlayer } }

    private let player: AVPlayer
    private let store: URL
    private var choices: [String: TrackChoice]
    private var key = ""
    private weak var playerItem: AVPlayerItem?
    private var audible: AVMediaSelectionGroup?
    private var legible: AVMediaSelectionGroup?
    private var voices: [AVMediaSelectionOption] = []
    private var texts: [AVMediaSelectionOption] = []
    private var inside: [TrackOption] = []
    private var selectionWatch: AnyCancellable?
    private var embedded: [String: AVMediaSelectionOption] = [:]
    private var files: [String: URL] = [:]
    private var output: AVPlayerItemLegibleOutput?
    private var file: Subtitles?
    private var fileTask: Task<Void, Never>?
    private var timeObserver: Any?

    init(player: AVPlayer, store: URL) {
        self.player = player
        self.store = store
        choices = JSONFile.load([String: TrackChoice].self, from: store) ?? [:]
    }

    /// 换片时先清空，新的一集读好以后再填。
    func reset() {
        fileTask?.cancel()
        stopFollowing()
        if let output { playerItem?.remove(output) }
        output = nil
        playerItem = nil
        selectionWatch = nil
        (voices, texts, inside) = ([], [], [])
        (audible, legible, file) = (nil, nil, nil)
        (embedded, files) = ([:], [:])
        (audios, subtitles, audio, subtitle, cues) = ([], [], nil, .off, [])
    }

    /// 在开始播放之前调用，音轨才不会先响一下别的语言。
    func prepare(_ item: AVPlayerItem, video: URL, key: String) async {
        let beside = await Task.detached(priority: .userInitiated) { SubtitleFiles.beside(video) }.value
        let audible = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        guard !Task.isCancelled else { return }
        self.key = key
        playerItem = item
        self.audible = audible
        self.legible = legible

        voices = audible?.options ?? []
        // 只在说外语时才出现的那种字幕，由系统自动显示，不列出来。
        texts = legible.map { AVMediaSelectionGroup.mediaSelectionOptions(from: $0.options, withoutMediaCharacteristics: [.containsOnlyForcedSubtitles]) } ?? []
        audios = list(voices, fallback: "音轨")
        inside = list(texts, fallback: "字幕")
        for b in beside { files[b.option.id] = b.url }
        subtitles = beside.map(\.option) + inside

        let choice = choices[key] ?? TrackChoice()
        if let wanted = choice.audio(from: audios) { apply(audio: wanted) }
        if let wanted = choice.subtitle(from: subtitles) { apply(subtitle: wanted) }
        readSelection()
        // 没选过的由系统按偏好语言挑，要等开播以后才知道挑了哪条。
        selectionWatch = NotificationCenter.default.publisher(for: AVPlayerItem.mediaSelectionDidChangeNotification, object: item)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.readSelection() }

        listen()
    }

    /// 从系统自动选的“强制字幕”换到同一条的完整字幕时，旧的输出不会再送字过来，所以每次换都用新的。
    private func listen() {
        if let output { playerItem?.remove(output) }
        output = nil
        guard !inside.isEmpty, let playerItem else { return }
        let fresh = AVPlayerItemLegibleOutput()
        fresh.suppressesPlayerRendering = !rendersInPlayer
        fresh.setDelegate(self, queue: .main)
        playerItem.add(fresh)
        output = fresh
    }

    func choose(audio option: TrackOption) {
        apply(audio: option)
        remember { $0.audio = option }
    }

    func choose(subtitle option: TrackOption) {
        apply(subtitle: option)
        remember { $0.subtitle = option }
    }

    /// 关掉的字幕，再打开时还是它。
    private var lastSubtitle: TrackOption?

    /// 返回换成了哪一条；没有字幕时返回 nil。
    func toggleSubtitles() -> TrackOption? {
        guard let first = subtitles.first else { return nil }
        if subtitle != .off {
            lastSubtitle = subtitle
            choose(subtitle: .off)
        } else { choose(subtitle: subtitles.first { $0 == lastSubtitle } ?? first) }
        return subtitle
    }

    func nextAudio() -> TrackOption? {
        guard audios.count > 1 else { return nil }
        let i = audio.flatMap { audios.firstIndex(of: $0) } ?? -1
        choose(audio: audios[(i + 1) % audios.count])
        return audio
    }

    private func remember(_ change: (inout TrackChoice) -> Void) {
        change(&choices[key, default: TrackChoice()])
        JSONFile.save(choices, to: store)
    }

    private func list(_ options: [AVMediaSelectionOption], fallback: String) -> [TrackOption] {
        let chinese = Locale(identifier: "zh-Hans")
        let named = TrackOption.numbered(options.map { o in
            let language = o.extendedLanguageTag.flatMap { $0 == "und" ? nil : $0 }
            return TrackOption(kind: .embedded, language: language, title: language == nil ? fallback : o.displayName(with: chinese))
        })
        for (option, name) in zip(options, named) { embedded[name.id + (option.mediaType == .audio ? "音" : "字")] = option }
        return named
    }

    private func readSelection() {
        audio = current(in: audible, voices, audios)
        if subtitle.kind != .file { subtitle = current(in: legible, texts, inside) ?? .off }
    }

    private func current(in group: AVMediaSelectionGroup?, _ options: [AVMediaSelectionOption], _ names: [TrackOption]) -> TrackOption? {
        guard let group, let selected = playerItem?.currentMediaSelection.selectedMediaOption(in: group), let i = options.firstIndex(of: selected) else { return nil }
        return names[i]
    }

    private func apply(audio option: TrackOption) {
        guard let audible, let real = embedded[option.id + "音"] else { return }
        playerItem?.select(real, in: audible)
        audio = option
    }

    private func apply(subtitle option: TrackOption) {
        fileTask?.cancel()
        stopFollowing()
        file = nil
        cues = []
        subtitle = option
        if let legible { playerItem?.select(embedded[option.id + "字"], in: legible) }
        listen()
        guard option.kind == .file, let url = files[option.id] else { return }
        fileTask = Task {
            let read = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: url)).flatMap { Subtitles(data: $0, fileExtension: url.pathExtension) } }.value
            guard !Task.isCancelled else { return }
            file = read
            follow()
        }
    }

    // MARK: 外挂字幕跟着时间走

    private func follow() {
        guard file != nil, timeObserver == nil else { return }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 12), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.show(at: time.seconds) }
        }
        show(at: player.currentTime().seconds)
    }

    private func stopFollowing() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private func show(at seconds: Double) {
        guard let file, seconds.isFinite else { return }
        let now = file.active(at: seconds)
        if now != cues { cues = now }
    }
}

extension PlayerTracks: AVPlayerItemLegibleOutputPushDelegate {
    nonisolated func legibleOutput(_ output: AVPlayerItemLegibleOutput, didOutputAttributedStrings strings: [NSAttributedString], nativeSampleBuffers: [Any], forItemTime itemTime: CMTime) {
        let text = strings.map(\.string)
        MainActor.assumeIsolated {
            guard output === self.output, subtitle.kind != .file else { return }
            let now = text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map { SubtitleCue(start: 0, end: 0, text: $0) }
            if now != cues { cues = now }
        }
    }
}

struct SubtitleOverlay: View {
    @ObservedObject var tracks: PlayerTracks
    /// 控件占掉的高度。
    let lift: CGFloat

    var body: some View {
        GeometryReader { g in
            let size = min(54, max(18, g.size.height * 0.042))
            let cues = tracks.cues
            ZStack {
                lines(cues.filter { !$0.isTop }, size).padding(.bottom, max(g.size.height * 0.05, lift)).frame(maxHeight: .infinity, alignment: .bottom)
                lines(cues.filter(\.isTop), size * 0.86).padding(.top, max(g.size.height * 0.05, lift * 0.8)).frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: g.size.width * 0.82).frame(maxWidth: .infinity)
        }
        .allowsHitTesting(false)
        .animation(.spring(duration: 0.32, bounce: 0), value: lift)
    }

    @ViewBuilder private func lines(_ cues: [SubtitleCue], _ size: CGFloat) -> some View {
        if !cues.isEmpty {
            Text(cues.map(\.text).joined(separator: "\n"))
                .font(.system(size: size, weight: .semibold)).lineSpacing(size * 0.14).multilineTextAlignment(.center)
                // 贴身一圈描边，亮画面上也看得清。
                .shadow(color: .black, radius: 0.8).shadow(color: .black.opacity(0.9), radius: 1.6).shadow(color: .black.opacity(0.55), radius: 6, y: 1)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
