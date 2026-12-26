import Foundation

public enum SearchText {
    /// 比较用的样子：小写，去掉音标、全半角差别、标点和空格，繁体转成简体。
    public static func plain(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let simple = folded.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? folded
        return String(String.UnicodeScalarView(simple.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    /// 汉字的拼音全拼和首字母，例如“花样年华”得到 huayangnianhua 和 hynh。没有汉字时返回空。
    static func pinyin(_ text: String) -> [String] {
        guard text.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }),
              let latin = text.applyingTransform(.mandarinToLatin, reverse: false) else { return [] }
        let syllables = latin.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }
        return [syllables.joined(), String(syllables.compactMap(\.first))]
    }
}

/// 一次搜索的结果，以及页面上面该放什么。
public struct SearchOutcome: Equatable, Sendable {
    /// 全部结果，最相关的在前。
    public var items: [ShelfItem] = []
    /// 明显就是在找这一部时才有。
    public var best: ShelfItem?
    /// 是按人名找到的，这个人的全名。和 `best` 不会同时有。
    public var person: String?

    public init(items: [ShelfItem] = [], best: ShelfItem? = nil, person: String? = nil) { self.items = items; self.best = best; self.person = person }

    /// 除了最佳匹配，其余的按分类分开，最相关的那一类在前。
    public var sections: [(category: Category, items: [ShelfItem])] {
        var order: [Category] = [], byCategory: [Category: [ShelfItem]] = [:]
        for item in items where item.id != best?.id {
            if byCategory[item.category] == nil { order.append(item.category) }
            byCategory[item.category, default: []].append(item)
        }
        return order.map { ($0, byCategory[$0]!) }
    }
}

/// 在本机的片单和片库里搜，不联网。建好就在后台准备，第一次搜索时多半已经备齐。
public struct SearchIndex: Sendable {
    private let table: Table

    public init(_ items: [ShelfItem]) {
        let table = Table(items)
        self.table = table
        if !items.isEmpty { DispatchQueue.global(qos: .utility).async { _ = table.rows } }
    }

    public func search(_ query: String) -> [ShelfItem] { hits(query).map(\.item) }

    public func find(_ query: String) -> SearchOutcome {
        let hits = hits(query), whole = Array(SearchText.plain(query).utf8)
        var outcome = SearchOutcome(items: hits.map(\.item))
        guard let first = hits.first else { return outcome }

        // 打的就是某部的片名。同名的有两部时说不准是哪一部。
        let exact = hits.filter(\.isExact)
        if !exact.isEmpty { outcome.best = exact.count == 1 ? exact[0].item : nil; return outcome }
        // 打的就是某个人的名字，哪怕也有片名里带着它。
        if let name = table.rows.lazy.flatMap(\.people).first(where: { $0.keys.has(whole, .first) })?.name { outcome.person = name; return outcome }

        let named = hits.filter(\.byTitle), opening = named.filter(\.isPrefix)
        // 只有一部片名对得上，或者只有一部是这样开头的、别的也没几部。
        if named.count == 1, named[0].isPrefix || hits.count == 1 { outcome.best = named[0].item }
        else if opening.count == 1, named.count <= 4, query.count > 1 { outcome.best = opening[0].item }
        else if named.isEmpty {
            // 只打了名字的一部分：每个结果都指向同一个人才算。
            let names = Dictionary(hits.flatMap(\.people).map { (SearchText.plain($0), $0) }, uniquingKeysWith: { a, _ in a })
            if names.count == 1, hits.allSatisfy({ !$0.people.isEmpty }) { outcome.person = names.first!.value }
            else if hits.count == 1 { outcome.best = first.item }
        }
        return outcome
    }

    private struct Hit {
        var item: ShelfItem
        var offset: Int
        var score: Int
        /// 整句正好就是片名；是片名或拼音的开头。
        var isExact: Bool
        var isPrefix: Bool
        /// 每个词都是在片名里找到的。
        var byTitle: Bool
        /// 每个词都对得上的那几个人。
        var people: [String]
    }

    /// 空格隔开的几个词要同时符合，或者整句连起来就是片名。片名对得上的排在前面，其次是人名，最后是歌名和类型。
    private func hits(_ query: String) -> [Hit] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Word(SearchText.plain(String($0))) }.filter { !$0.key.isEmpty }
        guard !words.isEmpty else { return [] }
        let whole = words.flatMap(\.key)
        return table.rows.enumerated().compactMap { offset, row -> Hit? in
            let title = row.titleScore(whole)
            var total = 0, byTitle = true, matched = true
            for word in words {
                guard let score = row.score(word) else { matched = false; break }
                total += score
                if score < 50 { byTitle = false }
            }
            guard matched || title != nil else { return nil }
            byTitle = byTitle && matched || title != nil
            let people = byTitle ? [] : row.people.filter { p in words.allSatisfy { $0.isLong && p.keys.has($0.key) } }.map(\.name)
            let score = max(matched ? total : 0, (title ?? 0) * words.count) + (title == 100 ? 1000 : 0) + (row.item.isPlayable ? 1 : 0)
            return Hit(item: row.item, offset: offset, score: score, isExact: title == 100, isPrefix: title.map { $0 != 60 } ?? false, byTitle: byTitle, people: people)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
    }

    private struct Word {
        var key: [UInt8]
        /// 单个字母会碰上太多人名和歌名，只拿来比片名。
        var isLong: Bool
        init(_ text: String) { key = Array(text.utf8); isLong = key.count > 1 }
    }

    /// 一部作品的几个名字连成一串，用换行隔开。直接比字节，几百部也是一瞬间。
    private struct Keys: Sendable {
        enum Place { case anywhere, start, whole, first }
        private var bytes: [UInt8]
        init(_ texts: [String]) { bytes = Array(("\n" + texts.map { $0 + "\n" }.joined()).utf8) }

        func has(_ key: [UInt8], _ place: Place = .anywhere) -> Bool {
            guard !key.isEmpty else { return false }
            let needle = switch place {
            case .anywhere: key
            case .start: [10] + key
            case .whole, .first: [10] + key + [10]
            }
            if place == .first { return bytes.starts(with: needle) }
            return bytes.withUnsafeBytes { hay in needle.withUnsafeBytes { memmem(hay.baseAddress!, hay.count, $0.baseAddress!, $0.count) != nil } }
        }
    }

    private struct Row: Sendable {
        var item: ShelfItem
        var titles: Keys
        var pinyin: Keys
        var people: [(name: String, keys: Keys)]
        var rest: Keys

        init(_ item: ShelfItem, _ text: Texts) {
            let e = item.entry
            var songs = (e?.songs ?? []) + (e?.tracks ?? [])
            if case .album(let a) = item.content { songs += a.tracks.map(\.title) }
            self.item = item
            titles = Keys(([item.title] + (e?.aliases ?? [])).map(text.plain))
            pinyin = Keys(text.pinyin(item.title))
            people = ((e?.makers ?? []) + (e?.cast ?? []) + [item.artist].compactMap { $0 }).map { ($0, Keys([text.plain($0)] + text.pinyin($0))) }
            rest = Keys((songs + (e?.genres ?? []) + [e?.group, e?.studio, item.year.map(String.init)].compactMap { $0 }).map(text.plain))
        }

        func titleScore(_ key: [UInt8]) -> Int? {
            if titles.has(key) { return titles.has(key, .whole) ? 100 : titles.has(key, .start) ? 80 : 60 }
            return pinyin.has(key, .start) ? 50 : nil
        }

        func score(_ word: Word) -> Int? {
            if let score = titleScore(word.key) { return score }
            guard word.isLong else { return nil }
            if people.contains(where: { $0.keys.has(word.key) }) { return 40 }
            return rest.has(word.key) ? 20 : nil
        }
    }

    /// 转拼音和繁简很慢，用到时才算，算过的留着。
    private final class Table: @unchecked Sendable {
        private let items: [ShelfItem]
        private let lock = NSLock()
        private var built: [Row]?
        init(_ items: [ShelfItem]) { self.items = items }
        var rows: [Row] {
            lock.withLock {
                if let built { return built }
                let rows = Texts.shared.lock.withLock { items.map { Row($0, Texts.shared) } }
                built = rows
                return rows
            }
        }
    }

    /// 点一下收藏就要重建一次索引，同样的字不用再转一遍。
    private final class Texts: @unchecked Sendable {
        static let shared = Texts()
        let lock = NSLock()
        private var plains: [String: String] = [:], pinyins: [String: [String]] = [:]
        func plain(_ text: String) -> String {
            if let known = plains[text] { return known }
            let value = SearchText.plain(text)
            plains[text] = value
            return value
        }
        func pinyin(_ text: String) -> [String] {
            if let known = pinyins[text] { return known }
            let value = SearchText.pinyin(text)
            pinyins[text] = value
            return value
        }
    }
}
