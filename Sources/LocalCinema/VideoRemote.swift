import LocalCinemaCore
import MediaPlayer
import SwiftUI

/// 键盘上的播放键、耳机按键和系统的“正在播放”。看片时归影片，退出播放后还给音乐。
@MainActor
final class VideoRemote {
    /// 换了数据文件夹就是在试软件，不去抢正在用的播放键。
    static let isEnabled = ProcessInfo.processInfo.environment["LOCALCINEMA_DATA_DIR"] == nil
    private(set) static weak var current: VideoRemote?
    /// 播放键现在归影片。小窗里的影片会让给正在放的音乐。
    static var isInCharge: Bool { current?.controller.map { !$0.isFloating || !AppModel.shared.music.isPlaying } ?? false }

    private weak var controller: PlayerController?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var artwork: (id: String, art: MPMediaItemArtwork)?
    private var artworkTask: Task<Void, Never>?

    func start(_ controller: PlayerController) {
        self.controller = controller
        Self.current = self
        guard Self.isEnabled else { return }
        let remote = MPRemoteCommandCenter.shared()
        on(remote.playCommand) { c, _ in if !c.isPlaying { c.togglePlay(from: "播放键") } }
        on(remote.pauseCommand) { c, _ in if c.isPlaying { c.togglePlay(from: "播放键") } }
        on(remote.togglePlayPauseCommand) { c, _ in c.togglePlay(from: "播放键") }
        on(remote.nextTrackCommand) { c, _ in c.playNext() }
        on(remote.previousTrackCommand) { c, _ in c.playPrevious() }
        on(remote.changePlaybackPositionCommand) { c, event in if let event = event as? MPChangePlaybackPositionCommandEvent { c.jump(to: event.positionTime) } }
        remote.changePlaybackPositionCommand.isEnabled = true
    }

    private func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (PlayerController, MPRemoteCommandEvent) -> Void) {
        targets.append((command, command.addTarget { [weak self] event in
            MainActor.assumeIsolated {
                guard let controller = self?.controller, Self.isInCharge else { return .noActionableNowPlayingItem }
                action(controller, event)
                return .success
            }
        }))
    }

    /// 换集、暂停、跳转、变速之后调用，中间的时间由系统自己往前走。
    func update() {
        guard Self.isEnabled, Self.isInCharge, let controller else { return }
        let remote = MPRemoteCommandCenter.shared(), center = MPNowPlayingInfoCenter.default()
        remote.nextTrackCommand.isEnabled = controller.item.next != nil
        remote.previousTrackCommand.isEnabled = controller.item.previous != nil
        var info = Self.info(controller)
        if let artwork, artwork.id == controller.item.id { info[MPMediaItemPropertyArtwork] = artwork.art } else { loadArtwork(controller.item) }
        center.nowPlayingInfo = info
        center.playbackState = controller.isPlaying ? .playing : .paused
    }

    static func info(_ c: PlayerController) -> [String: Any] {
        var info: [String: Any] = [MPMediaItemPropertyPlaybackDuration: c.duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: c.position,
                                   MPNowPlayingInfoPropertyPlaybackRate: c.isPlaying ? c.speed : 0, MPNowPlayingInfoPropertyDefaultPlaybackRate: c.speed,
                                   MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue]
        switch c.item {
        case .movie(let m): info[MPMediaItemPropertyTitle] = m.title
        case .episode(let s, _):
            info[MPMediaItemPropertyTitle] = c.item.subtitle ?? s.title
            info[MPMediaItemPropertyArtist] = s.title
        }
        return info
    }

    private func loadArtwork(_ item: PlayItem) {
        artworkTask?.cancel()
        artworkTask = Task {
            let model = AppModel.shared
            let request: ArtRequest
            switch item {
            case .movie(let m): request = .poster(m)
            case .episode(_, let e): request = .thumbnail(e)
            }
            guard let image = await model.artwork.image(for: request, root: model.availableRoot), !Task.isCancelled else { return }
            let size = CGSize(width: image.width, height: image.height)
            artwork = (item.id, MPMediaItemArtwork(boundsSize: size) { @Sendable _ in NSImage(cgImage: image, size: size) })
            update()
        }
    }

    func end() {
        artworkTask?.cancel()
        controller = nil
        guard Self.current === self else { return }
        Self.current = nil
        guard Self.isEnabled else { return }
        targets.forEach { $0.0.removeTarget($0.1) }
        targets = []
        let remote = MPRemoteCommandCenter.shared()
        remote.nextTrackCommand.isEnabled = true
        remote.previousTrackCommand.isEnabled = true
        remote.changePlaybackPositionCommand.isEnabled = false
        AppModel.shared.music.announce()
    }
}
