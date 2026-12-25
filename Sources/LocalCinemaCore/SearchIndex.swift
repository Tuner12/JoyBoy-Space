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

/// 在本机的片单和片库里搜，不联网。
public struct SearchIndex: Sendable {
    private struct Row: Sendable {
        var item: ShelfItem
        var titles: [String]
        var pinyin: [String]
        var people: [String]
        var rest: [String]
    }
    private let rows: [Row]

    public init(_ items: [ShelfItem]) {
        rows = items.map { item in
            let e = item.entry
            var songs = (e?.songs ?? []) + (e?.tracks ?? [])
            if case .album(let a) = item.content { songs += a.tracks.map(\.title) }
            let people = (e?.makers ?? []) + (e?.cast ?? []) + [item.artist].compactMap { $0 }
            return Row(item: item, titles: ([item.title] + (e?.aliases ?? [])).map(SearchText.plain), pinyin: SearchText.pinyin(item.title),
                       people: people.map(SearchText.plain) + people.flatMap(SearchText.pinyin),
                       rest: (songs + (e?.genres ?? []) + [e?.group, e?.studio, item.year.map(String.init)].compactMap { $0 }).map(SearchText.plain))
        }
    }

    /// 空格隔开的几个词要同时符合。片名对得上的排在前面，其次是人名，最后是歌名和类型。
    public func search(_ query: String) -> [ShelfItem] {
        let words = query.split(whereSeparator: \.isWhitespace).map { SearchText.plain(String($0)) }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        return rows.enumerated().compactMap { offset, row -> (score: Int, offset: Int, item: ShelfItem)? in
            var total = 0
            for word in words {
                guard let score = Self.score(word, row) else { return nil }
                total += score
            }
            return (total + (row.item.isPlayable ? 1 : 0), offset, row.item)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }.map(\.item)
    }

    private static func score(_ word: String, _ row: Row) -> Int? {
        if row.titles.contains(word) { return 100 }
        if row.titles.contains(where: { $0.hasPrefix(word) }) { return 80 }
        if row.titles.contains(where: { $0.contains(word) }) { return 60 }
        if row.pinyin.contains(where: { $0.hasPrefix(word) }) { return 50 }
        // 单个字母会碰上太多人名和歌名，只拿来比片名。
        guard word.count > 1 || !(word.unicodeScalars.first?.isASCII ?? false) else { return nil }
        if row.people.contains(where: { $0.contains(word) }) { return 40 }
        if row.rest.contains(where: { $0.contains(word) }) { return 20 }
        return nil
    }
}
