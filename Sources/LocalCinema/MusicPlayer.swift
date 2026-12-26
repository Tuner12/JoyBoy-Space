import AVFoundation
import LocalCinemaCore
import MediaPlayer
import SwiftUI

/// 放音乐：一张专辑从头到尾，窗口底部一条小控制条，键盘上的播放键也能用。
@MainActor
final class MusicPlayer: ObservableObject {
    @Published private(set) var item: ShelfItem?
    @Published private(set) var queue: [Track] = []
    @Published private(set) var index = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var position = 0.0
    @Published private(set) var duration = 0.0

    private let player = AVPlayer()
    private var root: URL?
    private var observers: [Any] = []

    var track: Track? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count }

    init() {
        player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        observers.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let ended = note.object as? AVPlayerItem
            MainActor.assumeIsolated { if let self, ended === self.player.currentItem, ended != nil { self.next() } }
        })
        guard VideoRemote.isEnabled else { return }
        let remote = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (MusicPlayer) -> Void) {
            command.addTarget { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.track != nil, !VideoRemote.isInCharge else { return .noActionableNowPlayingItem }
                    action(self)
                    return .success
                }
            }
        }
        on(remote.playCommand) { $0.resume() }
        on(remote.pauseCommand) { $0.pause() }
        on(remote.togglePlayPauseCommand) { $0.toggle() }
        on(remote.nextTrackCommand) { $0.next() }
        on(remote.previousTrackCommand) { $0.previous() }
    }

    func play(_ item: ShelfItem, tracks: [Track], at index: Int, root: URL, volume: Double) {
        self.item = item
        self.root = root
        queue = tracks
        player.volume = Float(VolumeCurve.output(forSlider: volume))
        load(index)
    }

    private func load(_ index: Int) {
        guard let root, queue.indices.contains(index) else { return }
        self.index = index
        position = 0
        duration = 0
        player.replaceCurrentItem(with: AVPlayerItem(url: queue[index].file.url(in: root)))
        resume()
    }

    func resume() {
        guard track != nil else { return }
        AppModel.shared.floating?.pauseForMusic()
        player.play()
        isPlaying = true
        announce()
    }

    func pause() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
        announce()
    }

    func toggle() { isPlaying ? pause() : resume() }
    func next() { if hasNext { load(index + 1) } else { stop() } }

    /// 放过三秒就回到开头，否则换上一首。
    func previous() {
        if position > 3 || index == 0 { seek(to: 0) } else { load(index - 1) }
    }

    func seek(to seconds: Double) {
        position = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        announce()
    }

    /// 放掉文件，否则硬盘推不出来。
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        item = nil
        queue = []
        isPlaying = false
        announce()
    }

    private func tick(_ seconds: Double) {
        guard let current = player.currentItem else { return }
        // 这首放不了就跳到下一首。
        if current.status == .failed { return next() }
        position = seconds.isFinite ? seconds : 0
        let total = current.duration.seconds
        if total.isFinite, total != duration { duration = total; announce() }
    }

    /// 写进系统的“正在播放”。看片时不写。
    func announce() {
        guard VideoRemote.isEnabled, !VideoRemote.isInCharge else { return }
        VideoRemote.enable(.music)
        let center = MPNowPlayingInfoCenter.default()
        guard let track, let item else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }
        center.nowPlayingInfo = [MPMediaItemPropertyTitle: track.title, MPMediaItemPropertyArtist: item.artist ?? "", MPMediaItemPropertyAlbumTitle: item.title,
                                 MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: position, MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
        center.playbackState = isPlaying ? .playing : .paused
    }
}

struct MiniPlayer: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var music: MusicPlayer

    var body: some View {
        ZStack(alignment: .bottom) {
            // 小窗播放时，原来的画面要留在窗口里，系统才接得住。
            if let floating = model.floating { VideoSurface(surface: floating.surface).frame(width: 320, height: 180).opacity(0).allowsHitTesting(false).accessibilityHidden(true) }
            bar
        }
    }

    @ViewBuilder private var bar: some View {
        if let item = music.item, let track = music.track {
            HStack(spacing: 14) {
                Button { model.open(item.id) } label: {
                    HStack(spacing: 12) {
                        Artwork(request: .card(item)).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(item.artist ?? item.title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                button("backward.fill", "上一首") { music.previous() }
                button(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "暂停" : "播放", size: 20) { music.toggle() }
                button("forward.fill", "下一首") { music.next() }.disabled(!music.hasNext).opacity(music.hasNext ? 1 : 0.35)
                button("xmark", "停止", size: 12) { music.stop() }
            }
            .padding(.leading, 10).padding(.trailing, 14).frame(width: 470, height: 66)
            .overlay(alignment: .bottom) {
                GeometryReader { g in
                    Rectangle().fill(.white.opacity(0.18))
                        .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: g.size.width * (music.duration > 0 ? min(1, music.position / music.duration) : 0)) }
                        // 线很细，点击范围放大到 12 点高。
                        .frame(height: 3).frame(height: 12, alignment: .bottom).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onEnded { if music.duration > 0 { music.seek(to: music.duration * min(1, max(0, $0.location.x / g.size.width))) } })
                }
                .frame(height: 12)
            }
            .background(.ultraThinMaterial)
            .background(Color(white: 0.08).opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)) }
            .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
            .padding(.bottom, 22)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func button(_ symbol: String, _ name: String, size: CGFloat = 15, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size)).frame(width: 30, height: 34).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}
