import Foundation

/// 解析 Jellyfin 风格的文件夹名和文件名。纯字符串处理，不碰硬盘。
public enum MediaNameParser {
    public struct TitleInfo: Equatable, Sendable {
        public var title: String
        public var year: Int?
        public var tmdbID: Int?
        /// 年份后面多出来的部分，例如 “片名 (2020) - 导演剪辑版” 里的 “导演剪辑版”。
        public var suffix: String?
    }

    public struct EpisodeInfo: Equatable, Sendable {
        public var season: Int?
        public var number: Int
        public var endNumber: Int?
        public var title: String?
    }

    /// `片名 (年份) [tmdbid-数字]`
    public static func parseTitle(_ rawName: String) -> TitleInfo {
        var name = rawName.precomposedStringWithCanonicalMapping
        var tmdbID: Int?
        if let m = firstMatch(#"[\[{]\s*tmdb(?:id)?\s*[-=]\s*(\d+)\s*[\]}]"#, in: name) {
            tmdbID = m.int(1)
        }
        name = name.replacingOccurrences(of: #"[\[{]\s*(?:tmdb|imdb|tvdb)(?:id)?\s*[-=][^\]}]*[\]}]"#, with: " ",
                                         options: [.regularExpression, .caseInsensitive])

        // 取最后一个括号里的四位年份，片名自带括号或数字（如《2012》）时不会认错。
        if let m = allMatches(#"[(（]\s*((?:18|19|20|21)\d{2})\s*[)）]"#, in: name).last, m.range.location > 0 {
            let ns = name as NSString
            let title = tidy(ns.substring(to: m.range.location))
            if !title.isEmpty {
                let suffix = tidy(ns.substring(from: m.range.location + m.range.length))
                return TitleInfo(title: title, year: m.int(1), tmdbID: tmdbID, suffix: suffix.isEmpty ? nil : suffix)
            }
        }
        let title = tidy(name)
        return TitleInfo(title: title.isEmpty ? rawName : title, year: nil, tmdbID: tmdbID, suffix: nil)
    }

    /// `剧名 S01E01 - 集名`，也认 `1x02`、`第 3 集`、`E05`。传入不带扩展名的文件名。
    public static func parseEpisode(_ rawName: String) -> EpisodeInfo? {
        let name = rawName.precomposedStringWithCanonicalMapping
        let ns = name as NSString

        func info(_ m: Match, season: Int?, number: Int?, end: Int?) -> EpisodeInfo? {
            guard let number else { return nil }
            let rest = tidy(ns.substring(from: m.range.location + m.range.length))
            let validEnd = end.flatMap { $0 > number ? $0 : nil }
            return EpisodeInfo(season: season, number: number, endNumber: validEnd, title: rest.isEmpty ? nil : rest)
        }

        if let m = firstMatch(#"(?<![A-Za-z0-9])S(\d{1,4})[\s._-]*E(\d{1,4})(?:\s*-?\s*E(\d{1,4}))?(?!\d)"#, in: name) {
            return info(m, season: m.int(1), number: m.int(2), end: m.int(3))
        }
        if let m = firstMatch(#"(?<![A-Za-z0-9])(\d{1,2})x(\d{2,3})(?![A-Za-z0-9])"#, in: name) {
            return info(m, season: m.int(1), number: m.int(2), end: nil)
        }
        if let m = firstMatch(#"第\s*([0-9]+|[〇零一二两三四五六七八九十百]+)\s*[集话話回]"#, in: name) {
            let season = firstMatch(#"第\s*([0-9]+|[〇零一二两三四五六七八九十百]+)\s*季"#, in: name).flatMap { number(from: $0.string(1)) }
            return info(m, season: season, number: number(from: m.string(1)), end: nil)
        }
        if let m = firstMatch(#"(?<![A-Za-z0-9])EP?\s*(\d{1,4})(?![A-Za-z0-9])"#, in: name) {
            return info(m, season: nil, number: m.int(1), end: nil)
        }
        return nil
    }

    /// `歌手 - 名字`。中间的横线两边要有空格，名字里自带的横线不算。
    public static func splitArtist(_ rawName: String) -> (artist: String?, title: String) {
        let name = tidy(rawName.precomposedStringWithCanonicalMapping)
        guard let r = name.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) else { return (nil, name) }
        return (String(name[..<r.lowerBound]), String(name[r.upperBound...]))
    }

    /// 去掉曲目前面的序号和歌手名：`01 - 歌手 - 歌名`、`1-03 歌名`、`02. 歌名`。
    public static func parseTrack(_ rawName: String, artist: String?) -> String {
        let name = tidy(rawName.precomposedStringWithCanonicalMapping)
        var title = name.replacingOccurrences(of: #"^(\d{1,2}-)?\d{1,3}(\s*[.、]\s*|\s+-\s+|\s+)(?=\S)"#, with: "", options: .regularExpression)
        if let artist, let split = Optional(splitArtist(title)), let first = split.artist, SearchText.plain(first) == SearchText.plain(artist) { title = split.title }
        return title.isEmpty ? name : title
    }

    /// `Season 01`、`S01`、`第一季`、`Specials`。不是季文件夹时返回 nil。
    public static func parseSeasonFolder(_ rawName: String) -> Int? {
        let name = rawName.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces)
        if ["specials", "special", "特别篇", "特別篇", "番外", "番外篇"].contains(name.lowercased()) { return 0 }
        if let m = firstMatch(#"^(?:Season|Series)[\s._-]*(\d{1,4})(?!\d)"#, in: name) { return m.int(1) }
        if let m = firstMatch(#"^S(\d{1,4})$"#, in: name) { return m.int(1) }
        if let m = firstMatch(#"第\s*([0-9]+|[〇零一二两三四五六七八九十百]+)\s*季"#, in: name) { return number(from: m.string(1)) }
        return nil
    }

    /// 阿拉伯数字或一百以内的中文数字。
    static func number(from text: String?) -> Int? {
        guard let text else { return nil }
        if let n = Int(text) { return n }
        let digits: [Character: Int] = ["〇": 0, "零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        var total = 0, current = 0
        for c in text {
            if let d = digits[c] { current = d }
            else if c == "十" { total += (current == 0 ? 1 : current) * 10; current = 0 }
            else if c == "百" { total += (current == 0 ? 1 : current) * 100; current = 0 }
            else { return nil }
        }
        return total + current
    }

    /// 去掉两端的空格和连接符，中间的保留（片名可能本来就有）。
    private static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—_.").union(.whitespacesAndNewlines))
    }

    // MARK: 正则小工具

    struct Match {
        let result: NSTextCheckingResult
        let source: NSString
        var range: NSRange { result.range }
        func string(_ i: Int) -> String? {
            let r = result.range(at: i)
            return r.location == NSNotFound ? nil : source.substring(with: r)
        }
        func int(_ i: Int) -> Int? { string(i).flatMap { Int($0) } }
    }

    private static func allMatches(_ pattern: String, in s: String) -> [Match] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { Match(result: $0, source: ns) }
    }

    private static func firstMatch(_ pattern: String, in s: String) -> Match? { allMatches(pattern, in: s).first }
}
