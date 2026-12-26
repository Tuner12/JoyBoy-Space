import LocalCinemaCore
import SwiftUI

/// 专辑页：封面和片名一列在上，曲目在下，宽窗口分成几列。硬盘上有的可以点开放，没有的变淡。
struct AlbumView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem

    fileprivate struct Row: Identifiable {
        var id: Int
        var title: String
        var track: Track?
        var loved: Bool
    }

    private var files: [Track] { if case .album(let a) = item.content { return a.tracks } else { return [] } }

    /// 以专辑的完整曲目为准，把硬盘上的文件对进去；对不上的文件接在后面。
    private var rows: [Row] {
        let loved = Set((item.entry?.songs ?? []).map(SearchText.plain))
        var names = item.entry?.tracks ?? []
        if names.isEmpty { names = files.isEmpty ? item.entry?.songs ?? [] : [] }
        var left = files
        var result = names.enumerated().map { i, name -> Row in
            let key = SearchText.plain(name)
            let hit = left.firstIndex { SearchText.plain($0.title) == key }.map { left.remove(at: $0) }
            return Row(id: i, title: name, track: hit, loved: loved.contains { !$0.isEmpty && (key == $0 || key.hasPrefix($0)) })
        }
        for t in left { result.append(Row(id: result.count, title: t.title, track: t, loved: loved.contains(SearchText.plain(t.title)))) }
        return result
    }

    var body: some View {
        let rows = rows
        DetailShell(item: item, veil: 0.55) { size in hero(size, count: rows.count) } extra: { size in
            if !rows.isEmpty { TrackList(rows: rows, item: item, columns: min(3, max(1, Int(size.width / 560)), max(1, rows.count / 5)), music: model.music).padding(.horizontal, Theme.margin - 12) }
            RelatedRail(item: item)
        }
    }

    private func hero(_ size: CGSize, count: Int) -> some View {
        let notes = model.notes(for: item), cover = min(340, max(230, size.width * 0.215)), scale = min(1.3, max(0.92, size.width / 1320))
        return HStack(alignment: .bottom, spacing: 40) {
            Artwork(request: .poster(item)).frame(width: cover, height: cover).modifier(CardFrame())
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(TitleStyle.pick(for: item).font((item.title.count > 18 ? 40 : 60) * scale)).lineLimit(3).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                    PeopleLine(names: [item.artist].compactMap { $0 }, size: 18).padding(.top, 10)
                    Text([item.year.map(String.init), notes.genres?.nilIfEmpty, count > 0 ? "\(count) 首" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
                    if let problem = model.problem { DetailProblem(problem: problem).padding(.top, 16) }
                }
                .shadow(color: .black.opacity(0.35), radius: 8)
                HStack(spacing: 12) {
                    if !files.isEmpty { AlbumPlayButton(item: item, music: model.music).disabled(model.problem != nil) }
                    FavoriteButton(item: item)
                    DetailMoreMenu(item: item) {}
                }
                .padding(.top, model.problem == nil ? 24 : 14)
            }
        }
    }
}

/// 正在放这张专辑时，主按钮变成暂停和继续。
private struct AlbumPlayButton: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    @ObservedObject var music: MusicPlayer
    var body: some View {
        let mine = music.item?.id == item.id, playing = mine && music.isPlaying
        DetailPlayButton(title: playing ? "暂停" : mine ? "继续" : "播放", symbol: playing ? "pause.fill" : "play.fill") { mine ? music.toggle() : model.playMusic(item) }
    }
}

private struct TrackList: View {
    @EnvironmentObject private var model: AppModel
    let rows: [AlbumView.Row]
    let item: ShelfItem
    let columns: Int
    /// 播放位置每秒变好几次，只在这一层看着它，各行只在换歌和暂停时重画。
    @ObservedObject var music: MusicPlayer

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(Array(Columns.split(rows, into: columns).enumerated()), id: \.offset) { _, column in
                VStack(spacing: 0) {
                    ForEach(column) { row in
                        let current = row.track != nil && music.track?.id == row.track?.id
                        TrackRow(number: row.id + 1, title: row.title, loved: row.loved, playable: row.track != nil, current: current, playing: current && music.isPlaying) {
                            guard let track = row.track else { return }
                            current ? music.toggle() : model.playMusic(item, track: track)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct TrackRow: View {
    let number: Int
    let title: String
    let loved: Bool
    let playable: Bool
    let current: Bool
    let playing: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Group {
                    if hovering, playable { Image(systemName: playing ? "pause.fill" : "play.fill").foregroundStyle(current ? Theme.accent : .white) }
                    else if current { PlayingBars(playing: playing) }
                    else { Text("\(number)").monospacedDigit().foregroundStyle(.white.opacity(0.5)) }
                }
                .font(.system(size: 13)).frame(width: 22)
                Text(title).font(.system(size: 15, weight: current ? .semibold : .regular)).foregroundStyle(current ? Theme.accent : .white).lineLimit(1)
                Spacer(minLength: 0)
                if loved { Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(Theme.accent).accessibilityLabel("收藏的歌") }
            }
            .padding(.horizontal, 12).frame(height: 44)
            .background(.white.opacity(hovering && playable ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(hovering && playable ? 0 : 0.07)).frame(height: 1).padding(.horizontal, 12) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).allowsHitTesting(playable).opacity(playable || loved ? 1 : 0.5)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(playable ? .isButton : [])
        .accessibilityLabel(["\(number)", title, loved ? "收藏的歌" : nil, playing ? "正在播放" : nil].compactMap { $0 }.joined(separator: "，"))
        .accessibilityAction { if playable { action() } }
    }
}

/// 正在放的那首前面跳动的小音柱。系统开了“减弱动态效果”时停在原处。
private struct PlayingBars: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || still)) { context in
            Canvas { drawing, size in
                let time = context.date.timeIntervalSinceReferenceDate
                for i in 0..<4 {
                    let phase = Double(i)
                    // 两个不同步的波叠在一起，看上去不重复。
                    let wave = 0.5 + 0.28 * sin(time * (6.1 + phase * 0.9) + phase * 1.7) + 0.22 * sin(time * (9.7 - phase * 1.1) + phase * 2.9)
                    let level = !playing ? 0.22 : still ? [0.5, 0.95, 0.65, 0.8][i] : max(0.2, wave)
                    let height = size.height * level
                    drawing.fill(Path(roundedRect: CGRect(x: Double(i) * 4, y: size.height - height, width: 2.5, height: height), cornerRadius: 1.25), with: .color(Theme.accent))
                }
            }
        }
        .frame(width: 14.5, height: 13).accessibilityHidden(true)
    }
}
