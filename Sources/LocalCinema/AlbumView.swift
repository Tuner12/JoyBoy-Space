import LocalCinemaCore
import SwiftUI

/// 专辑页：左边封面，右边曲目。硬盘上有的可以点开放，没有的变淡。
struct AlbumView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    @State private var tint = Theme.base

    private struct Row: Identifiable {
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
        let notes = model.notes(for: item)
        ScrollView {
            VStack(alignment: .leading, spacing: 56) {
                HStack(alignment: .top, spacing: 52) {
                    VStack(alignment: .leading, spacing: 22) {
                        Artwork(request: .poster(item)).frame(width: 340, height: 340).modifier(CardFrame())
                        if files.isEmpty {
                            Button { model.revealFolder(for: item) } label: { Label(model.root == nil ? "选择片库文件夹…" : "打开片库文件夹", systemImage: "folder") }.buttonStyle(GlassButtonStyle(height: 48))
                        } else {
                            Button { model.playMusic(item) } label: { Label("播放", systemImage: "play.fill") }.buttonStyle(PlayButtonStyle()).disabled(model.problem != nil)
                        }
                        FavoriteButton(item: item)
                    }
                    .frame(width: 340)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.title).font(TitleStyle.pick(for: item).font(item.title.count > 18 ? 38 : 52)).lineLimit(3).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                        PeopleLine(names: [item.artist].compactMap { $0 }).font(.system(size: 20))
                        Text([item.year.map(String.init), notes.genres?.nilIfEmpty].compactMap { $0 }.joined(separator: "  |  ")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                        VStack(spacing: 0) { ForEach(rows) { TrackRow(number: $0.id + 1, title: $0.title, loved: $0.loved, track: $0.track, item: item, music: model.music) } }.padding(.top, 18)
                    }
                    .frame(maxWidth: 760, alignment: .leading)
                }
                .padding(.horizontal, Theme.margin)
                RelatedRail(item: item)
            }
            .padding(.top, 112).padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            ZStack {
                tint
                Artwork(request: .backdrop(item)) { image in withAnimation(.easeInOut(duration: 0.5)) { tint = Theme.tint(from: image) } }.opacity(0.55)
                LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.95)], startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            Button { model.back() } label: { Label("返回", systemImage: "chevron.left") }
                .buttonStyle(GlassButtonStyle(height: 34)).fixedSize().keyboardShortcut(.cancelAction)
                .padding(.leading, Theme.margin).padding(.top, 48).ignoresSafeArea()
        }
    }
}

private struct TrackRow: View {
    @EnvironmentObject private var model: AppModel
    let number: Int
    let title: String
    let loved: Bool
    let track: Track?
    let item: ShelfItem
    @ObservedObject var music: MusicPlayer
    @State private var hovering = false

    private var current: Bool { track != nil && music.track?.id == track?.id }

    var body: some View {
        Button { if let track { current ? music.toggle() : model.playMusic(item, track: track) } } label: {
            HStack(spacing: 16) {
                Group {
                    if current { Image(systemName: music.isPlaying ? "speaker.wave.2.fill" : "pause.fill").foregroundStyle(Theme.accent) }
                    else if hovering, track != nil { Image(systemName: "play.fill") }
                    else { Text("\(number)").monospacedDigit().foregroundStyle(.white.opacity(0.5)) }
                }
                .font(.system(size: 13)).frame(width: 26, alignment: .trailing)
                Text(title).font(.system(size: 15, weight: current ? .semibold : .regular)).foregroundStyle(current ? Theme.accent : .white).lineLimit(1)
                Spacer()
                if loved { Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(Theme.accent).accessibilityLabel("收藏的歌") }
            }
            .padding(.horizontal, 12).frame(height: 40)
            .background(.white.opacity(hovering && track != nil ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).allowsHitTesting(track != nil).opacity(track == nil && !loved ? 0.62 : 1)
        .onHover { hovering = $0 }
        .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.07)).frame(height: 1) }
    }
}
