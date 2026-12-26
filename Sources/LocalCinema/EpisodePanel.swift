import LocalCinemaCore
import SwiftUI

/// 看剧时从右边滑出来的选集。
struct EpisodePanel: View {
    let series: Series
    let current: Episode
    let isPlaying: Bool
    /// 用上下键挑到的那一集。
    let cursor: String?
    let choose: (Episode) -> Void
    let close: () -> Void
    @State private var selectedSeason: Int?

    static let width: CGFloat = 404

    var body: some View {
        let season = series.seasons.first { $0.number == (selectedSeason ?? current.season) } ?? series.seasons[0]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if series.seasons.count == 1 { Text(season.displayName).font(.system(size: 18, weight: .bold)) } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) { ForEach(series.seasons) { chip($0, on: $0.number == season.number) } }
                    }
                    .scrollIndicators(.never)
                }
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.7)).frame(width: 32, height: 32) }
                    .buttonStyle(PlayerIconStyle()).help("收起").accessibilityLabel("收起选集")
            }
            .padding(.leading, 20).padding(.trailing, 14).frame(height: 64)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(season.episodes) { e in EpisodeRow(episode: e, isCurrent: e.id == current.id, isPicked: e.id == cursor, isPlaying: isPlaying) { choose(e) }.id(e.id) }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 14)
                }
                .id(season.number)
                .onAppear { proxy.scrollTo(cursor ?? current.id, anchor: .center) }
                .onChange(of: cursor) { _, id in
                    guard let id else { return }
                    selectedSeason = series.seasons.first { $0.episodes.contains { $0.id == id } }?.number
                    withAnimation(.spring(duration: 0.3, bounce: 0)) { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .frame(width: Self.width)
        .background(Color(white: 0.1).opacity(0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        // 点在空隙里不要变成点画面。
        .contentShape(Rectangle()).onTapGesture {}
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    private func chip(_ s: Season, on: Bool) -> some View {
        Button { selectedSeason = s.number } label: {
            Text(s.displayName).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 13).frame(height: 30)
                .foregroundStyle(on ? Color(white: 0.08) : .white).background(on ? .white : .white.opacity(0.12), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct EpisodeRow: View {
    @EnvironmentObject private var model: AppModel
    let episode: Episode
    let isCurrent: Bool
    let isPicked: Bool
    let isPlaying: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let p = model.progress[episode.id]
        Button(action: action) {
            HStack(spacing: 14) {
                Artwork(request: .thumbnail(episode)).frame(width: 136, height: 77)
                    .overlay(alignment: .bottom) {
                        if let p, p.isInProgress {
                            ProgressBar(fraction: p.fraction, height: 3).padding(7)
                                .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 32) }
                        }
                    }
                    .overlay {
                        if isCurrent {
                            Image(systemName: "waveform").font(.system(size: 20, weight: .bold)).symbolEffect(.variableColor.iterative, isActive: isPlaying)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.45))
                        }
                    }
                    .overlay(alignment: .topTrailing) { if p?.watched == true, !isCurrent { WatchedBadge().scaleEffect(0.8).padding(4) } }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    if episode.title != nil, episode.number != nil { Text(episode.numberLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(isCurrent ? Theme.accent : .white.opacity(0.6)) }
                    Text(episode.displayTitle).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    if let d = model.duration(of: episode.file, id: episode.id) { Text(Format.duration(d)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)) }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(.white.opacity(isPicked ? 0.24 : isCurrent ? 0.13 : hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering).animation(.easeOut(duration: 0.15), value: isPicked)
        .accessibilityLabel("播放 \(episode.numberLabel) \(episode.title ?? "")").accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
