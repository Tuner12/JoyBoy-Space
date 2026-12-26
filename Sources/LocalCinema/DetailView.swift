import LocalCinemaCore
import SwiftUI

/// 影剧详情页。首屏像一张电影海报：画面铺满，左下一列是片名、资料、简介和操作。
struct DetailScreen<Extra: View>: View {
    @EnvironmentObject private var model: AppModel
    let shelf: ShelfItem
    let facts: [String]
    let item: PlayItem?
    /// 首屏下面露出多少下一屏的内容。
    let peek: CGFloat
    @ViewBuilder var extra: () -> Extra

    @State private var editingNotes = false
    @State private var justMarked: JustMarked?

    private var progress: WatchProgress? { item.flatMap { model.progress[$0.id] } }
    private var notes: TitleNotes { model.notes(for: shelf) }
    private var info: MediaInfo? { item.flatMap { model.mediaInfo[$0.file.fingerprint] } }

    var body: some View {
        DetailShell(item: shelf, peek: peek) { size in hero(size) } extra: { _ in extra() }
            .sheet(isPresented: $editingNotes) { NotesEditor(id: shelf.id, title: shelf.title, initial: notes) }
    }

    private func hero(_ size: CGSize) -> some View {
        // 窗口越大片名越大，文字行宽跟着放宽一点。
        let scale = min(1.3, max(0.92, size.width / 1320))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TitleArt(item: shelf, size: 66 * scale).padding(.bottom, 20)
                factsRow
                VStack(alignment: .leading, spacing: 12) {
                    if let overview = notes.overview?.nilIfEmpty { DetailOverview(text: overview) }
                    PeopleLine(names: (shelf.entry?.makers ?? []) + (shelf.entry?.cast ?? []))
                }
                .frame(maxWidth: 620 * min(1.12, scale), alignment: .leading).padding(.top, 14)
                if let problem = model.problem { DetailProblem(problem: problem).padding(.top, 20) }
            }
            .shadow(color: .black.opacity(0.35), radius: 8)
            actions.padding(.top, model.problem == nil ? 24 : 14)
        }
    }

    private var factsRow: some View {
        let length = item.flatMap { model.duration(of: $0.file, id: $0.id).map(Format.duration) } ?? shelf.entry?.minutes.map { "\($0) 分钟" }
        let line = (facts + [length, notes.genres?.nilIfEmpty, shelf.entry?.studio]).compactMap { $0 }.joined(separator: " · ")
        let tags = [notes.certificate?.nilIfEmpty].compactMap { $0 } + (info?.badges ?? [])
        return DetailFlow {
            Text(line).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            if !tags.isEmpty {
                HStack(spacing: 6) { ForEach(tags, id: \.self) { DetailTag($0) } }
                    .help(source ?? "").accessibilityElement(children: .ignore).accessibilityLabel((tags + [source].compactMap { $0 }).joined(separator: "，"))
            }
            if let ratings = notes.ratings, !ratings.isEmpty { RatingsRow(ratings: ratings) }
        }
    }

    /// 标签上放不下的片源细节，鼠标停在标签上时显示。
    private var source: String? {
        guard let item, let info else { return nil }
        return (info.details(fileExtension: item.file.fileExtension) + [Format.size(item.file.size)]).joined(separator: " · ")
    }

    /// 刚把一集标为已看时的样子。标完后“当前这一集”马上变成下一集，整排按钮也会挪位；
    /// 鼠标离开那个勾之前先停在原样，再点一下就是撤销，不会误标下一集或点到旁边的收藏。
    private struct JustMarked { var item: PlayItem, before: WatchProgress? }

    private var actions: some View {
        let item = justMarked?.item ?? item, progress = justMarked.map(\.before) ?? progress
        return HStack(spacing: 12) {
            if let item {
                DetailPlayButton(title: PlayPrompt.text(progress: progress, episode: item.episode?.shortLabel), progress: progress) { model.play(item) }
                    .disabled(model.problem != nil)
                if progress?.isInProgress == true {
                    Button { model.play(item, fromStart: true) } label: { Label("从头播放", systemImage: "backward.end.fill") }
                        .buttonStyle(DetailCircleStyle()).disabled(model.problem != nil).help("从头播放").transition(.opacity)
                }
                // 整部看完时只留一个勾，单集的在分集卡片上改。
                if let episode = item.episode, justMarked != nil || model.state(of: shelf).status != .watched { watchedButton(item, episode).transition(.opacity) }
                MarkMenu(item: shelf)
            } else { MarkPicker(item: shelf) }
            FavoriteButton(item: shelf)
            DetailMoreMenu(item: shelf) {
                Button("编辑简介和评分…") { editingNotes = true }
                Divider()
            }
        }
        .animation(DetailMetrics.spring, value: progress)
    }

    private func watchedButton(_ item: PlayItem, _ episode: Episode) -> some View {
        let watched = model.progress[item.id]?.watched == true
        let name = (watched ? "标为没看过 " : "标为已看 ") + episode.shortLabel
        return Button {
            if let old = justMarked { model.restore(old.before, id: old.item.id); justMarked = nil }
            else if watched { model.setWatched(false, id: item.id, duration: nil) }
            else { justMarked = JustMarked(item: item, before: progress); model.setWatched(true, id: item.id, duration: info?.duration) }
        } label: { Label(name, systemImage: "checkmark") }
            .buttonStyle(DetailCircleStyle(isOn: watched)).help(name)
            .onHover { if !$0 { justMarked = nil } }
    }
}

private extension PlayItem {
    var episode: Episode? { if case .episode(_, let e) = self { return e } else { return nil } }
}

struct NotesEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    let title: String
    /// 演员、分级这些不能在这里改，保存时要原样带回去。
    let initial: TitleNotes
    @State private var overview: String
    @State private var genres: String
    @State private var douban: String
    @State private var imdb: String
    @State private var tomatoes: String

    init(id: String, title: String, initial: TitleNotes) {
        self.id = id
        self.title = title
        self.initial = initial
        _overview = State(initialValue: initial.overview ?? "")
        _genres = State(initialValue: initial.genres ?? "")
        _douban = State(initialValue: initial.ratings?.douban.map(Ratings.outOfTen) ?? "")
        _imdb = State(initialValue: initial.ratings?.imdb.map(Ratings.outOfTen) ?? "")
        _tomatoes = State(initialValue: initial.ratings?.rottenTomatoes.map { "\(Int($0.rounded()))" } ?? "")
    }

    private var badScore: Bool {
        [(douban, 10.0), (imdb, 10), (tomatoes, 100)].contains { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty && Ratings.parse($0.0, max: $0.1) == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("编辑「\(title)」").font(.headline)
            TextField("类型", text: $genres).textFieldStyle(.roundedBorder)
            TextEditor(text: $overview).font(.system(size: 14)).lineSpacing(4).frame(height: 170).scrollContentBackground(.hidden).padding(6)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("简介")
            HStack(spacing: 14) {
                scoreField("豆瓣", "0–10", $douban)
                scoreField("IMDb", "0–10", $imdb)
                scoreField("烂番茄 %", "0–100", $tomatoes)
            }
            if badScore { Text("评分无效").font(.caption).foregroundStyle(Theme.accent) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { save() }.keyboardShortcut(.return, modifiers: .command).disabled(badScore)
            }
        }
        .padding(22).frame(width: 520)
    }

    private func scoreField(_ label: String, _ range: String, _ text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 13)).fixedSize()
            TextField(range, text: text).textFieldStyle(.roundedBorder).accessibilityLabel(label)
        }
    }

    private func save() {
        var notes = initial
        notes.overview = overview.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        notes.genres = genres.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var ratings = initial.ratings ?? Ratings()
        ratings.douban = Ratings.parse(douban, max: 10)
        ratings.imdb = Ratings.parse(imdb, max: 10)
        ratings.rottenTomatoes = Ratings.parse(tomatoes, max: 100)
        notes.ratings = ratings.isEmpty ? nil : ratings
        model.saveNotes(notes, id: id)
        dismiss()
    }
}

struct TitleView: View {
    let item: ShelfItem
    var body: some View {
        switch item.content {
        case .movie(let m): MovieView(item: item, movie: m)
        case .series(let s): SeriesView(item: item, series: s)
        case .album: AlbumView(item: item)
        case .none: if item.category == .music { AlbumView(item: item) } else { PosterOnlyView(item: item) }
        }
    }
}

/// 详情页下面那一排“更多”。
struct RelatedRail: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    private struct Input: Equatable { var id: String; var shelf: [ShelfItem] }
    @State private var memo = Memo<Input, [ShelfItem]>()
    var body: some View {
        let more = memo(Input(id: item.id, shelf: model.shelf)) { Shelf.related(to: item, in: model.shelf) }
        if !more.isEmpty { Rail(title: "更多", items: more) }
    }
}

/// 硬盘上还没有文件的一部：资料和同类影片。
struct PosterOnlyView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var body: some View {
        DetailScreen(shelf: item, facts: [item.year.map(String.init)].compactMap { $0 }, item: nil, peek: 318) {
            CastRow(cast: model.notes[item.id]?.cast ?? [])
            RelatedRail(item: item)
        }
    }
}

struct MovieView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    let movie: Movie
    var body: some View {
        let cast = model.notes[movie.id]?.cast ?? []
        DetailScreen(shelf: item, facts: [movie.year.map(String.init), movie.edition].compactMap { $0 }, item: .movie(movie), peek: cast.isEmpty && item.entry == nil ? 0 : 318) {
            CastRow(cast: cast)
            RelatedRail(item: item)
        }
    }
}

struct SeriesView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    let series: Series
    @State private var selectedSeason: Int?

    var body: some View {
        let current = ContinueWatching.primaryEpisode(in: series, progress: model.progress)
        let season = series.seasons.first { $0.number == (selectedSeason ?? current?.season) } ?? series.seasons[0]
        DetailScreen(shelf: item, facts: [series.year.map(String.init), series.countLabel].compactMap { $0 }, item: current.map { .episode(series, $0) }, peek: 285) {
            VStack(alignment: .leading, spacing: 16) {
                if series.seasons.count == 1 { Text(season.displayName).font(.system(size: 22, weight: .bold)).padding(.horizontal, Theme.margin) }
                else { SeasonTabs(seasons: series.pickerSeasons, selected: season.number) { n in withAnimation(.easeInOut(duration: 0.25)) { selectedSeason = n } } }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 340), spacing: 20, alignment: .top)], alignment: .leading, spacing: 30) {
                    ForEach(season.episodes) { EpisodeCard(series: series, episode: $0, isCurrent: $0.id == current?.id) }
                }
                .padding(.horizontal, Theme.margin)
                .id(season.number).transition(.opacity)
            }
            CastRow(cast: model.notes[series.id]?.cast ?? [], series: series)
            RelatedRail(item: item)
        }
    }
}

/// 选季：和其他排的标题同样大小，选中的亮着，季数多时可以横滑。
private struct SeasonTabs: View {
    let seasons: [Season]
    let selected: Int
    let select: (Int) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 28) {
                    ForEach(seasons) { s in
                        Button { select(s.number) } label: { Text(s.displayName).font(.system(size: 22, weight: .bold)).fixedSize() }
                            .buttonStyle(TabStyle(isOn: s.number == selected))
                            .accessibilityAddTraits(s.number == selected ? .isSelected : []).id(s.number)
                    }
                }
            }
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent).scrollIndicators(.never)
            .onAppear { reader.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { withAnimation(DetailMetrics.spring) { reader.scrollTo(selected, anchor: .center) } }
        }
    }

    private struct TabStyle: ButtonStyle {
        let isOn: Bool
        func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, isOn: isOn) }
        struct Inner: View {
            let configuration: Configuration
            let isOn: Bool
            @State private var hovering = false
            var body: some View {
                configuration.label.foregroundStyle(.white.opacity(isOn ? 1 : hovering ? 0.72 : 0.4)).contentShape(Rectangle())
                    .animation(.easeOut(duration: 0.15), value: hovering)
                    .onHover { hovering = $0 }
            }
        }
    }
}

struct EpisodeCard: View {
    @EnvironmentObject private var model: AppModel
    let series: Series
    let episode: Episode
    /// 主按钮要播的就是这一集。
    var isCurrent = false

    var body: some View {
        let p = model.progress[episode.id], notes = model.notes[episode.id]
        let duration = model.duration(of: episode.file, id: episode.id)
        let time = p.flatMap { $0.isInProgress ? "剩 " + Format.duration($0.remaining) : nil } ?? duration.map(Format.duration)
        Button { model.play(.episode(series, episode)) } label: {
            VStack(alignment: .leading, spacing: 12) {
                Artwork(request: .thumbnail(episode))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        if let p, p.isInProgress {
                            ProgressBar(fraction: p.fraction).padding(12)
                                .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 56) }
                        }
                    }
                    .overlay(alignment: .topTrailing) { if p?.watched == true { WatchedBadge().padding(10) } }
                    .overlay { PlayGlyph() }
                    .modifier(CardFrame())
                    .overlay { if isCurrent { RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: 1.5) } }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 0) {
                        Text(episode.numberLabel).foregroundStyle(isCurrent ? Theme.accent : .white.opacity(0.6))
                        Text([time, notes?.ratings?.community.map { "★ " + Ratings.outOfTen($0) }].compactMap { $0 }.map { " · " + $0 }.joined()).foregroundStyle(.white.opacity(0.6))
                    }
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1)
                    if let title = episode.title { Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(2) }
                    if let overview = notes?.overview?.nilIfEmpty {
                        Text(overview).font(.system(size: 13)).lineSpacing(4).lineLimit(3).foregroundStyle(.white.opacity(0.7)).padding(.top, 1).help(overview)
                    }
                }
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(["播放 \(episode.numberLabel) \(episode.title ?? "")", time, p?.watched == true ? "已看完" : nil].compactMap { $0 }.joined(separator: "，"))
        .contextMenu {
            Button("从头播放") { model.play(.episode(series, episode), fromStart: true) }
            if p?.watched == true { Button("标为没看过") { model.setWatched(false, id: episode.id, duration: nil) } }
            else { Button("标为已看完") { model.setWatched(true, id: episode.id, duration: duration) } }
        }
    }
}
