import LocalCinemaCore
import SwiftUI

/// 详情页的首屏：剧照铺满，左下是片名和播放按钮，右边是片源信息和简介。
struct DetailScreen<Extra: View>: View {
    @EnvironmentObject private var model: AppModel
    let shelf: ShelfItem
    let facts: [String]
    let item: PlayItem?
    /// 首屏下面露出多少下一屏的内容。
    let peek: CGFloat
    @ViewBuilder var extra: () -> Extra

    @State private var tint = Theme.base
    @State private var dropTargeted = false
    @State private var editingNotes = false
    @State private var scrolled: CGFloat = 0

    private var progress: WatchProgress? { item.flatMap { model.progress[$0.id] } }
    private var ownerID: String { shelf.id }
    private var notes: TitleNotes { model.notes(for: shelf) }
    private var info: MediaInfo? { item.flatMap { model.mediaInfo[$0.file.fingerprint] } }

    var body: some View {
        GeometryReader { g in
            let heroHeight = max(540, g.size.height - peek)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero.frame(width: g.size.width, height: heroHeight, alignment: .bottomLeading)
                    extra().frame(width: g.size.width, alignment: .leading)
                }
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .scrollView).minY } action: { scrolled = $0 }
            }
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    tint
                    Artwork(request: .backdrop(shelf)) { image in withAnimation(.easeInOut(duration: 0.5)) { tint = Theme.tint(from: image) } }
                        .frame(width: g.size.width, height: max(heroHeight, g.size.width * 9 / 16))
                        .overlay {
                            LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.2), .init(color: tint.opacity(0.15), location: 0.42),
                                                   .init(color: tint.opacity(0.86), location: 0.78), .init(color: tint, location: 1)], startPoint: .top, endPoint: .bottom)
                        }
                        .overlay { LinearGradient(colors: [tint.opacity(0.7), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.55, y: 0.5)) }
                        // 往下滚时背景渐渐退到后面，文字不会压在人脸上看不清。
                        .overlay { tint.opacity(min(0.88, max(0, scrolled / 320))) }
                }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) { backButton }
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.accent, lineWidth: 4).ignoresSafeArea() } }
        .onDrop(of: ImageDrop.types, isTargeted: $dropTargeted) { providers in
            // 竖图当海报，横图当背景。
            ImageDrop.load(providers) { data in model.setArtwork(data, ownerID: ownerID, kind: NSImage(data: data).map { $0.size.width > $0.size.height } == true ? .backdrop : .poster) }
        }
        .sheet(isPresented: $editingNotes) { NotesEditor(id: ownerID, title: shelf.title, initial: notes) }
    }

    private var backButton: some View {
        Button { model.back() } label: { Label("返回", systemImage: "chevron.left") }
            .buttonStyle(GlassButtonStyle(height: 34)).fixedSize()
            .background(.ultraThinMaterial.opacity(min(1, max(0, scrolled / 80))), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .keyboardShortcut(.cancelAction)
            .padding(.leading, 56).padding(.top, 48)
            .ignoresSafeArea()
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 26) {
            TitleArt(item: shelf)
            HStack(alignment: .bottom, spacing: 32) {
                buttons.frame(width: 310)
                infoColumn.frame(maxWidth: 620, alignment: .leading)
            }
        }
        .padding(.horizontal, 56).padding(.bottom, 34)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if let item {
                Button { model.play(item) } label: { Label(playLabel, systemImage: "play.fill") }
                    .buttonStyle(PlayButtonStyle()).disabled(model.problem != nil)
                    .keyboardShortcut(.defaultAction)
                HStack(spacing: 12) {
                    Button { model.play(item, fromStart: true) } label: { Label("从头", systemImage: "backward.end.fill") }
                        .buttonStyle(GlassButtonStyle()).disabled(model.problem != nil)
                    // 电影用下面的“看完”，这里只管单集。
                    if case .episode = item {
                        let watched = progress?.watched == true
                        Button { model.setWatched(!watched, id: item.id, duration: info?.duration) } label: { Label(watched ? "已看完" : "标为已看", systemImage: watched ? "checkmark.circle.fill" : "checkmark.circle") }
                            .buttonStyle(GlassButtonStyle())
                    }
                }
            } else {
                Button { model.revealFolder(for: shelf) } label: { Label(model.root == nil ? "选择片库文件夹…" : "打开片库文件夹", systemImage: "folder") }.buttonStyle(GlassButtonStyle(height: 48))
            }
            if let info, let item {
                Text([info.resolutionLabel, info.isHDR ? "HDR" : nil, info.videoCodec].compactMap { $0 }.joined(separator: " ") + " · " + item.file.fileExtension.uppercased())
                    .font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 38)
                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            }
        }
    }

    private var infoColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let problem = model.problem { Label(problem.title, systemImage: "externaldrive.badge.xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent) }
            Text((facts + [shelf.entry?.studio, notes.certificate?.nilIfEmpty].compactMap { $0 }).joined(separator: "  |  ")).font(.system(size: 15, weight: .semibold))
            if let ratings = notes.ratings, !ratings.isEmpty { RatingsRow(ratings: ratings) }
            if let item {
                Text(([itemLabel] + [model.duration(of: item.file, id: item.id).map(Format.duration), Format.size(item.file.size), info?.audioLabel]).compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 14)).foregroundStyle(.white.opacity(0.75))
            }
            PeopleLine(names: (shelf.entry?.makers ?? []) + (shelf.entry?.cast ?? []))
            notesBlock.padding(.top, 5)
        }
        .shadow(color: .black.opacity(0.35), radius: 6)
    }

    private var itemLabel: String? {
        if case .episode(_, let e)? = item { return e.shortLabel }
        return nil
    }

    private var playLabel: String {
        guard let progress, progress.isInProgress else { return [progress?.watched == true ? "重新播放" : "播放", itemLabel].compactMap { $0 }.joined(separator: " ") }
        return ["继续播放", itemLabel, Format.clock(progress.position)].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder private var notesBlock: some View {
        if let genres = notes.genres?.nilIfEmpty { Text(genres).font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)) }
        if let overview = notes.overview?.nilIfEmpty { Text(overview).font(.system(size: 15)).lineSpacing(5).lineLimit(5).help(overview) }
        HStack(spacing: 18) {
            if shelf.category != .music { MarkPicker(item: shelf) }
            FavoriteButton(item: shelf)
            Menu {
                Button("编辑简介和评分…") { editingNotes = true }
                Divider()
                ArtworkMenu(ownerID: ownerID)
            } label: { Label("编辑", systemImage: "pencil").font(.system(size: 13, weight: .medium)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.white.opacity(0.7))
        }
    }
}

struct RatingsRow: View {
    let ratings: Ratings
    var body: some View {
        HStack(spacing: 20) {
            ForEach(ratings.entries, id: \.source) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if entry.source == "社区评分" { Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(Theme.star) }
                    Text(entry.score).font(.system(size: 18, weight: .bold)).monospacedDigit()
                    // 星星就代表社区评分，其他评分才需要写来源。
                    if entry.source != "社区评分" { Text(entry.source).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)) }
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(entry.source) \(entry.score)")
            }
        }
    }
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

/// 点名字就搜这个人的其他作品。
struct PeopleLine: View {
    @EnvironmentObject private var model: AppModel
    let names: [String]

    private var text: AttributedString {
        var line = AttributedString()
        for (i, name) in names.enumerated() {
            if i > 0 { line += AttributedString("  ·  ") }
            var part = AttributedString(name)
            part.link = URL(string: "joyboy:" + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
            part.foregroundColor = .white
            line += part
        }
        return line
    }

    var body: some View {
        if !names.isEmpty {
            Text(text).font(.system(size: 14, weight: .medium)).lineSpacing(4).foregroundStyle(.white.opacity(0.5)).tint(.white)
                .environment(\.openURL, OpenURLAction { url in
                    if let name = url.absoluteString.dropFirst("joyboy:".count).removingPercentEncoding { model.search(for: name) }
                    return .handled
                })
        }
    }
}

/// 想看、在看、看完，三选一，再点一次取消。
struct MarkPicker: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var body: some View {
        let state = model.state(of: item)
        HStack(spacing: 2) {
            ForEach(WatchStatus.allCases, id: \.self) { s in
                let on = state.status == s
                Button { model.mark(s, item) } label: {
                    Label(s.rawValue + (on ? state.episodes.map { " \($0.done)/\($0.total)" } ?? "" : ""), systemImage: s.symbol).labelStyle(MarkLabel(showsIcon: on))
                        .font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(on ? Color(white: 0.08) : .white.opacity(0.75))
                        .padding(.horizontal, 12).frame(height: 28).background(.white.opacity(on ? 0.94 : 0), in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(.white.opacity(0.13), in: Capsule())
        .animation(.easeOut(duration: 0.15), value: state)
    }

    private struct MarkLabel: LabelStyle {
        let showsIcon: Bool
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 5) {
                if showsIcon { configuration.icon.font(.system(size: 10, weight: .bold)) }
                configuration.title
            }
        }
    }
}

struct FavoriteButton: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var body: some View {
        Button { model.toggleFavorite(item) } label: {
            Label(item.isFavorite ? "已收藏" : "收藏", systemImage: item.isFavorite ? "heart.fill" : "heart").font(.system(size: 13, weight: .medium))
                .foregroundStyle(item.isFavorite ? Theme.accent : .white.opacity(0.7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    var body: some View {
        let more = Shelf.related(to: item, in: model.shelf)
        if !more.isEmpty { Rail(title: "更多", items: more).padding(.bottom, 56) }
    }
}

/// 硬盘上还没有文件的一部：资料和同类影片。
struct PosterOnlyView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    var body: some View {
        DetailScreen(shelf: item, facts: [item.category.rawValue, item.year.map(String.init), item.entry?.minutes.map { "\($0) 分钟" }].compactMap { $0 }, item: nil, peek: 330) {
            VStack(alignment: .leading, spacing: 0) {
                let cast = model.notes[item.id]?.cast ?? []
                if !cast.isEmpty { CastRow(cast: cast).padding(.bottom, 56) }
                RelatedRail(item: item)
            }
        }
    }
}

struct MovieView: View {
    @EnvironmentObject private var model: AppModel
    let item: ShelfItem
    let movie: Movie
    var body: some View {
        let cast = model.notes[movie.id]?.cast ?? []
        DetailScreen(shelf: item, facts: [item.category.rawValue, movie.year.map(String.init), movie.edition].compactMap { $0 }, item: .movie(movie), peek: cast.isEmpty ? (item.entry == nil ? 0 : 330) : 230) {
            VStack(alignment: .leading, spacing: 0) {
                if let p = model.progress[movie.id], p.isInProgress { ProgressBar(fraction: p.fraction).padding(.horizontal, 56).padding(.bottom, 24) }
                CastRow(cast: cast).padding(.bottom, 56)
                RelatedRail(item: item)
            }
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
        DetailScreen(shelf: item, facts: [item.category.rawValue, series.year.map(String.init), "\(series.seasons.count) 季 \(series.allEpisodes.count) 集"].compactMap { $0 },
                     item: current.map { .episode(series, $0) }, peek: 285) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    if series.seasons.count == 1 { Text(season.displayName).font(.system(size: 20, weight: .bold)) } else {
                        ForEach(series.seasons) { s in
                            Button { selectedSeason = s.number } label: {
                                Text(s.displayName).font(.system(size: 15, weight: .semibold))
                                    .padding(.horizontal, 16).frame(height: 34)
                                    .foregroundStyle(s.number == season.number ? Color(white: 0.08) : .white)
                                    .background(s.number == season.number ? .white : .white.opacity(0.12), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260, maximum: 340), spacing: 22, alignment: .top)], alignment: .leading, spacing: 28) {
                    ForEach(season.episodes) { EpisodeCard(series: series, episode: $0) }
                }
            }
            .padding(.horizontal, 56).padding(.bottom, 44)
            CastRow(cast: model.notes[series.id]?.cast ?? [], series: series).padding(.bottom, 56)
            RelatedRail(item: item)
        }
    }
}

struct EpisodeCard: View {
    @EnvironmentObject private var model: AppModel
    let series: Series
    let episode: Episode

    var body: some View {
        let p = model.progress[episode.id]
        let duration = model.duration(of: episode.file, id: episode.id)
        Button { model.play(.episode(series, episode)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Artwork(request: .thumbnail(episode))
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        if let p, p.isInProgress {
                            ProgressBar(fraction: p.fraction).padding(11)
                                .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 56) }
                        }
                    }
                    .overlay(alignment: .topTrailing) { if p?.watched == true { WatchedBadge().padding(9) } }
                    .overlay { PlayGlyph() }
                    .modifier(CardFrame())
                VStack(alignment: .leading, spacing: 4) {
                    Text(episode.number == nil || episode.title == nil ? episode.displayTitle : "\(episode.numberLabel)  \(episode.title!)").font(.system(size: 15, weight: .semibold)).lineLimit(2)
                    Text([duration.map(Format.duration), model.notes[episode.id]?.ratings?.community.map { "★ " + Ratings.outOfTen($0) }, p.flatMap { $0.isInProgress ? "看到 \(Format.clock($0.position))" : nil }, p?.watched == true ? "已看完" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.62))
                    if let overview = model.notes[episode.id]?.overview?.nilIfEmpty {
                        Text(overview).font(.system(size: 13)).lineSpacing(3).lineLimit(3).foregroundStyle(.white.opacity(0.78)).padding(.top, 3).help(overview)
                    }
                }
            }
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("播放 \(episode.numberLabel) \(episode.title ?? "")")
        .contextMenu {
            Button("从头播放") { model.play(.episode(series, episode), fromStart: true) }
            if p?.watched == true { Button("标为没看过") { model.setWatched(false, id: episode.id, duration: nil) } }
            else { Button("标为已看完") { model.setWatched(true, id: episode.id, duration: duration) } }
        }
    }
}
