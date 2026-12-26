import AppKit
import Combine
import LocalCinemaCore
import SwiftUI
import UniformTypeIdentifiers

/// 可以播放的一项，把电影和剧集统一起来给播放器用。
enum PlayItem: Hashable, Identifiable {
    case movie(Movie)
    case episode(Series, Episode)

    var id: String {
        switch self {
        case .movie(let m): return m.id
        case .episode(_, let e): return e.id
        }
    }
    var file: MediaFile {
        switch self {
        case .movie(let m): return m.file
        case .episode(_, let e): return e.file
        }
    }
    var title: String {
        switch self {
        case .movie(let m): return m.title
        case .episode(let s, _): return s.title
        }
    }
    var subtitle: String? {
        switch self {
        case .movie(let m): return [m.year.map(String.init), m.edition].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
        case .episode(_, let e): return [e.shortLabel, e.title].compactMap { $0 }.joined(separator: " · ")
        }
    }
    var next: PlayItem? {
        guard case .episode(let s, let e) = self else { return nil }
        return s.episode(after: e).map { .episode(s, $0) }
    }
}

struct Notice: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var symbol = "exclamationmark.triangle.fill"
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel(paths: ProcessInfo.processInfo.environment["LOCALCINEMA_DATA_DIR"].map { AppPaths(root: URL(fileURLWithPath: $0), bundled: AppPaths.builtIn) } ?? .standard)
    nonisolated static let suggestedPath = NSHomeDirectory() + "/Movies"

    enum Tab: Hashable {
        case home, wall(LocalCinemaCore.Category)
        static let all: [Tab] = [.home] + LocalCinemaCore.Category.allCases.map(Tab.wall)
        var title: String {
            switch self {
            case .home: return "首页"
            case .wall(let c): return c.rawValue
            }
        }
    }

    private struct LibraryIndex: Codable {
        var root: String
        var library: Library
    }

    let paths: AppPaths
    let artwork: ArtworkService
    let music = MusicPlayer()
    private let progressStore: ProgressStore

    @Published var settings: AppSettings { didSet { if settings != oldValue { JSONFile.save(settings, to: paths.settings) } } }
    @Published private(set) var library = Library() { didSet { rebuildShelf() } }
    private var catalog: [CatalogEntry] = []
    private var favorites: [String: Bool] = [:]
    @Published private(set) var marks: [String: WatchMark] = [:]
    @Published var hiddenContinue: [String: Date] = [:]
    /// 片单和片库对上号之后，界面上能看到的全部海报。
    @Published private(set) var shelf: [ShelfItem] = []
    /// 首页第一排。
    @Published private(set) var picks: [ShelfItem] = []
    private var shelfByID: [String: ShelfItem] = [:]
    private var searchIndex = SearchIndex([])
    @Published private(set) var isScanning = false
    /// 扫描迟迟没有结果，通常是 macOS 的权限弹窗在等用户回答。
    @Published private(set) var isScanSlow = false
    /// 片库当前打不开的原因；nil 表示正常。
    @Published private(set) var problem: LibraryError?
    @Published private(set) var progress: [String: WatchProgress] = [:]
    @Published private(set) var notes: [String: TitleNotes] = [:]
    /// 软件自带的资料。用户改过的才存进数据文件夹。
    private let bundledNotes: [String: TitleNotes]
    @Published private(set) var mediaInfo: [String: MediaInfo] = [:]
    /// 用户换了海报后加一，让图片重新加载。
    @Published private(set) var artRevision = 0
    @Published var tab: Tab = .home
    /// 每个分类的海报墙正在看哪一组，没有就是全部。
    @Published var wallGroups: [LocalCinemaCore.Category: String] = [:]
    /// 打开的详情页，后开的在后面，返回时依次退出。
    @Published private(set) var path: [String] = []
    let typed = TypedQuery()
    var query: String { get { typed.text } set { typed.text = newValue } }
    /// 加一就把光标放进搜索框。
    @Published var searchRequests = 0
    @Published var player: PlayerController?
    /// 正在小窗里播放的那个，这时主窗口是片库。
    @Published var floating: PlayerController?
    @Published var notice: Notice?

    private var scanTask: Task<Void, Never>?
    private var rescanNeeded = false
    private var infoTask: Task<Void, Never>?
    private var observers: [AnyCancellable] = []

    init(paths: AppPaths) {
        self.paths = paths
        artwork = ArtworkService(paths: paths)
        settings = JSONFile.loadKeeping(AppSettings.self, from: paths.settings) ?? AppSettings()
        progressStore = ProgressStore(fileURL: paths.progress)
        progress = progressStore.all
        bundledNotes = paths.bundledNotes.flatMap { JSONFile.load([String: TitleNotes].self, from: $0) } ?? [:]
        notes = bundledNotes.merging(JSONFile.loadKeeping([String: TitleNotes].self, from: paths.notes) ?? [:]) { $1 }
        mediaInfo = JSONFile.load([String: MediaInfo].self, from: paths.mediaInfo) ?? [:]
        if let index = JSONFile.load(LibraryIndex.self, from: paths.libraryIndex), index.root == settings.libraryPath { library = index.library }
        favorites = JSONFile.loadKeeping([String: Bool].self, from: paths.favorites) ?? [:]
        marks = JSONFile.loadKeeping([String: WatchMark].self, from: paths.marks) ?? [:]
        hiddenContinue = JSONFile.loadKeeping([String: Date].self, from: paths.hiddenContinue) ?? [:]
        loadCatalog()
        if progressStore.recoveredFrom != nil { notice = Notice(title: "观看进度损坏，已重新开始记录") }
        watchVolumes()
        if settings.libraryPath != nil { refresh() }
    }

    // MARK: 片库

    var root: URL? { settings.libraryPath.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    /// 片库现在能读时才有值；图片服务据此决定能不能去硬盘上取图。
    var availableRoot: URL? { problem == nil ? root : nil }

    func useLibrary(path: String) {
        if settings.libraryPath != path {
            library = Library()
            self.path = []
        }
        settings.libraryPath = path
        problem = nil
        refresh()
    }

    func chooseLibraryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "用作片库"
        panel.directoryURL = URL(fileURLWithPath: settings.libraryPath ?? Self.suggestedPath)
        if panel.runModal() == .OK, let url = panel.url { useLibrary(path: url.path) }
    }

    func refresh() {
        loadCatalog()
        guard let root else { return }
        // 扫描途中又插上或拔掉了硬盘：等这次结束再扫一遍。
        if isScanning { rescanNeeded = true; return }
        isScanning = true
        let slowTimer = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { isScanSlow = true }
        }
        scanTask = Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try LibraryScanner().scan(root: root) } }.value
            slowTimer.cancel()
            isScanSlow = false
            isScanning = false
            if self.root != root || rescanNeeded {
                rescanNeeded = false
                refresh()
                return
            }
            switch result {
            case .success(let fresh):
                problem = nil
                library = fresh
                JSONFile.save(LibraryIndex(root: root.path, library: fresh), to: paths.libraryIndex)
                loadMediaInfo(root: root)
            case .failure(let error):
                // 保留上次的片库和全部进度，只告诉用户现在读不到。
                problem = error as? LibraryError ?? .unreadable(path: root.path, reason: error.localizedDescription)
            }
        }
    }

    private func loadCatalog() {
        let fresh = JSONFile.load([CatalogEntry].self, from: paths.catalog) ?? []
        if fresh != catalog || shelf.isEmpty {
            catalog = fresh
            rebuildShelf()
        }
    }

    private func rebuildShelf() {
        shelf = Shelf.items(library: library, catalog: catalog, favorites: favorites)
        picks = Shelf.picks(shelf)
        shelfByID = Dictionary(shelf.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        searchIndex = SearchIndex(shelf)
    }

    func item(_ id: String) -> ShelfItem? { shelfByID[id] }

    /// 一个分类里按组分开。片单里没有的（只在硬盘上）归到“片库”，排最前。
    func groups(in category: LocalCinemaCore.Category) -> [(title: String, items: [ShelfItem])] {
        var order: [String] = [], byGroup: [String: [ShelfItem]] = [:]
        for item in shelf where item.category == category {
            let group = item.entry?.group.nilIfEmpty ?? "片库"
            if byGroup[group] == nil { order.append(group) }
            byGroup[group, default: []].append(item)
        }
        let listed = catalog.filter { $0.category == category }.map(\.group)
        func rank(_ g: String) -> Int { g == "片库" ? -1 : listed.firstIndex(of: g) ?? Int.max }
        return order.sorted { rank($0) < rank($1) }.map { ($0, byGroup[$0]!) }
    }
    var results: [ShelfItem] { searchIndex.search(query) }
    func find(_ query: String) async -> SearchOutcome { await Task.detached(priority: .userInitiated) { [searchIndex] in searchIndex.find(query) }.value }

    func toggleFavorite(_ item: ShelfItem) {
        favorites[item.id] = !item.isFavorite
        JSONFile.save(favorites, to: paths.favorites)
        rebuildShelf()
    }

    // MARK: 想看、在看、看完

    func state(of item: ShelfItem) -> WatchState { WatchState.of(item, progress: progress, mark: marks[item.id]) }

    /// 再点一次同一个标记就是取消。
    func mark(_ status: WatchStatus, _ item: ShelfItem) {
        let next = state(of: item).status == status ? nil : status
        // 有文件的，看完和取消看完要同时改播放记录，“继续观看”和选集里的勾才对得上。
        if next == .watched || (next == nil && status == .watched) {
            switch item.content {
            case .movie(let m): setWatched(next == .watched, id: m.id, duration: duration(of: m.file, id: m.id))
            case .series(let s): for e in s.allEpisodes { setWatched(next == .watched, id: e.id, duration: duration(of: e.file, id: e.id)) }
            case .album, .none: break
            }
        }
        marks[item.id] = WatchMark(status: next, updatedAt: Date())
        JSONFile.save(marks, to: paths.marks)
    }

    func open(_ id: String) { if path.last != id { path.append(id) } }
    func back() { if !path.isEmpty { path.removeLast() } }

    func show(_ tab: Tab, group: String? = nil) {
        path = []
        query = ""
        if case .wall(let category) = tab { wallGroups[category] = group }
        self.tab = tab
    }

    /// 从详情页点导演、演员的名字：回到列表并搜这个人。
    func search(for name: String) {
        path = []
        query = name
    }

    /// 在访达里打开该放文件的那个文件夹，只是打开，不新建也不写入。
    func revealFolder(for item: ShelfItem) {
        guard let root else { return chooseLibraryFolder() }
        let names = item.category == .music ? LibraryScanner.musicFolderNames : item.entry?.kind == .movie ? LibraryScanner.movieFolderNames : LibraryScanner.seriesFolderNames
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        NSWorkspace.shared.open(folders.first { names.contains($0.lastPathComponent.lowercased()) } ?? root)
    }

    private func watchVolumes() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: center.publisher(for: NSWorkspace.didUnmountNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in if self?.problem != nil { self?.refresh() } }
            .store(in: &observers)
    }

    private func loadMediaInfo(root: URL) {
        infoTask?.cancel()
        let files = library.movies.map(\.file) + library.series.flatMap(\.allEpisodes).map(\.file)
        let missing = files.filter { mediaInfo[$0.fingerprint] == nil }
        guard !missing.isEmpty else { return }
        infoTask = Task {
            for file in missing {
                if Task.isCancelled { return }
                guard let info = try? await MediaInfo.load(from: file.url(in: root)) else { continue }
                mediaInfo[file.fingerprint] = info
                JSONFile.save(mediaInfo, to: paths.mediaInfo)
            }
        }
    }

    func duration(of file: MediaFile, id: String) -> Double? {
        mediaInfo[file.fingerprint]?.duration ?? progress[id].flatMap { $0.duration > 0 ? $0.duration : nil }
    }

    var continueItems: [ContinueItem] { ContinueWatching.items(library: library, progress: progress, hidden: hiddenContinue) }

    // MARK: 进度

    func record(_ item: PlayItem, position: Double, duration: Double) {
        progressStore.record(id: item.id, position: position, duration: duration)
        progress = progressStore.all
    }

    func setWatched(_ watched: Bool, id: String, duration: Double?) {
        if watched { progressStore.markWatched(id: id, duration: duration) } else { progressStore.clear(id: id) }
        progress = progressStore.all
    }

    /// 撤销刚才的“标为已看”，看到哪里也一起还原。
    func restore(_ old: WatchProgress?, id: String) {
        progressStore.restore(old, id: id)
        progress = progressStore.all
    }

    // MARK: 播放

    /// 海报上的“播放”该放哪一个：电影就是它自己，剧集接着上次看到的那集。
    func playItem(for item: ShelfItem) -> PlayItem? {
        switch item.content {
        case .movie(let m): return .movie(m)
        case .series(let s): return ContinueWatching.primaryEpisode(in: s, progress: progress).map { .episode(s, $0) }
        case .album, .none: return nil
        }
    }

    func playMusic(_ item: ShelfItem, track: Track? = nil) {
        guard case .album(let album) = item.content, let root else { return }
        let index = track.flatMap { t in album.tracks.firstIndex { $0.id == t.id } } ?? 0
        Task {
            if let problem = await Self.check(album.tracks[index].file, root: root) {
                notice = problem
                refresh()
                return
            }
            music.play(item, tracks: album.tracks, at: index, root: root, volume: settings.volume)
        }
    }

    func play(_ item: PlayItem, fromStart: Bool = false) {
        guard let root, player == nil else { return }
        music.pause()
        let start = fromStart ? 0 : (progress[item.id]?.position ?? 0), asked = Date()
        Task {
            if let problem = await Self.check(item.file, root: root) {
                notice = problem
                refresh()
                return
            }
            // 等硬盘的时候合上了盖子，醒来不要突然开始放。
            guard player == nil, Date().timeIntervalSince(asked) < 30 else { return }
            player = PlayerController(model: self, root: root, item: item, startAt: start, fromStart: fromStart)
        }
    }

    func closePlayer() {
        guard let player else { return }
        player.shutDown()
        self.player = nil
    }

    /// 在后台检查，硬盘休眠或失去响应时不会卡住界面。
    static func check(_ file: MediaFile, root: URL) async -> Notice? {
        await Task.detached {
            do { try LibraryScanner.checkRoot(root) } catch {
                return (error as? LibraryError).map { Notice(title: $0.title, symbol: "externaldrive.badge.xmark") }
            }
            if FileManager.default.fileExists(atPath: file.url(in: root).path) { return nil }
            return Notice(title: "找不到这个视频文件")
        }.value
    }

    // MARK: 海报和简介

    func setArtwork(_ data: Data, ownerID: String, kind: ArtKind) {
        Task {
            if await artwork.saveCustom(data, ownerID: ownerID, kind: kind) { artRevision += 1 }
            else { notice = Notice(title: "这张图片打不开") }
        }
    }

    func chooseArtwork(ownerID: String, kind: ArtKind) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = "使用这张图片"
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) { setArtwork(data, ownerID: ownerID, kind: kind) }
    }

    func resetArtwork(ownerID: String) {
        Task {
            await artwork.removeCustom(ownerID: ownerID)
            artRevision += 1
        }
    }

    /// 用户填的优先，没填的用片单里的。
    func notes(for item: ShelfItem) -> TitleNotes {
        var n = notes[item.id] ?? TitleNotes()
        // TMDB 有三个剧集类型一直没有中文名，Jellyfin 里存的就是英文。
        for (english, chinese) in [("Sci-Fi & Fantasy", "科幻奇幻"), ("Action & Adventure", "动作冒险"), ("War & Politics", "战争政治")] { n.genres = n.genres?.replacingOccurrences(of: english, with: chinese) }
        guard let e = item.entry else { return n }
        n.overview = n.overview?.nilIfEmpty ?? e.overview
        n.genres = n.genres?.nilIfEmpty ?? e.genres.joined(separator: "、").nilIfEmpty
        if let imdb = e.imdb, n.ratings?.imdb == nil {
            var ratings = n.ratings ?? Ratings()
            ratings.imdb = imdb
            n.ratings = ratings
        }
        return n
    }

    func saveNotes(_ value: TitleNotes, id: String) {
        notes[id] = value.isEmpty ? bundledNotes[id] : value
        JSONFile.save(notes.filter { bundledNotes[$0.key] != $0.value }, to: paths.notes)
    }
}

extension LibraryError {
    /// 界面上只说这一句，配一个按钮。
    var title: String {
        switch self {
        case .notFound(_, _?): return "找不到片库硬盘"
        case .notFound: return "找不到片库文件夹"
        case .permissionDenied: return "没有读取硬盘的权限"
        case .notALibrary: return "这个文件夹里没有影视或音乐"
        case .unreadable: return "片库读取失败"
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
