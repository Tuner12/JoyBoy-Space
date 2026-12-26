import Foundation

/// 一句字幕。
public struct SubtitleCue: Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String
    /// 用 `\an8` 之类标在画面上方的，多半是招牌、注释，不和对白挤在一起。
    public var isTop: Bool

    public init(start: Double, end: Double, text: String, isTop: Bool = false) {
        self.start = start
        self.end = end
        self.text = text
        self.isTop = isTop
    }
}

/// 从 `.srt`、`.ass` 读出来的一整份字幕，按时间排好。
public struct Subtitles: Equatable, Sendable {
    public let cues: [SubtitleCue]
    /// 到第 n 句为止最晚的结束时间，往回找时知道什么时候可以停。
    private let latestEnd: [Double]

    public init(cues: [SubtitleCue]) {
        let sorted = cues.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
        self.cues = sorted
        var latest = -Double.infinity
        latestEnd = sorted.map { latest = max(latest, $0.end); return latest }
    }

    public init?(data: Data, fileExtension: String) {
        guard let text = Self.decode(data) else { return nil }
        let cues = fileExtension.lowercased() == "srt" ? Self.parseSRT(text) : Self.parseASS(text)
        guard !cues.isEmpty else { return nil }
        self.init(cues: cues)
    }

    /// 这一刻该显示的几句。ASS 常把同一句叠好几层做描边，只留一份。
    public func active(at time: Double) -> [SubtitleCue] {
        var low = 0, high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        var found: [SubtitleCue] = []
        while low > 0, latestEnd[low - 1] > time {
            low -= 1
            if cues[low].end > time { found.append(cues[low]) }
        }
        var seen = Set<String>()
        return found.reversed().filter { seen.insert($0.text).inserted }
    }

    // MARK: 编码

    /// 依次认 BOM、没有 BOM 的 UTF-16、UTF-8，最后当作 GBK。
    static func decode(_ data: Data) -> String? {
        let head = [UInt8](data.prefix(4096))
        if head.isEmpty { return nil }
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if head.starts(with: [0xFF, 0xFE]) { return utf16(data.dropFirst(2), littleEndian: true) }
        if head.starts(with: [0xFE, 0xFF]) { return utf16(data.dropFirst(2), littleEndian: false) }
        // 时间轴全是数字，用 UTF-16 存时每隔一个字节就是 0；别的编码里不会有 0。
        let zeros = head.indices.filter { head[$0] == 0 }
        if zeros.count * 8 > head.count { return utf16(data, littleEndian: zeros.filter { $0 % 2 == 1 }.count * 2 > zeros.count) }

        let utf8 = String(decoding: data, as: UTF8.self)
        let broken = utf8.unicodeScalars.reduce(0) { $0 + ($1 == "\u{FFFD}" ? 1 : 0) }
        // 个别字节坏掉的 UTF-8 仍按 UTF-8 读；GBK 按 UTF-8 读会满屏都是乱码。
        if broken * 20 <= data.reduce(0, { $0 + ($1 >= 0x80 ? 1 : 0) }) { return utf8 }
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        return String(data: data, encoding: gbk) ?? utf8
    }

    private static func utf16(_ data: Data, littleEndian: Bool) -> String {
        let b = [UInt8](data)
        let units = stride(from: 0, to: b.count - 1, by: 2).map { littleEndian ? UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 : UInt16(b[$0]) << 8 | UInt16(b[$0 + 1]) }
        return String(decoding: units, as: UTF16.self)
    }

    private static func lines(of text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    }

    // MARK: SRT

    /// 只靠带 `-->` 的时间行来断句，缺序号、缺空行、多空行的文件都读得出来。
    static func parseSRT(_ text: String) -> [SubtitleCue] {
        let lines = lines(of: text)
        let marks = lines.indices.filter { lines[$0].contains("-->") }
        return marks.enumerated().compactMap { n, i in
            let sides = lines[i].components(separatedBy: "-->")
            guard sides.count == 2, let start = seconds(sides[0]), let end = seconds(sides[1]), end > start else { return nil }
            var body = lines[(i + 1)..<(n + 1 < marks.count ? marks[n + 1] : lines.count)].map { $0.trimmingCharacters(in: .whitespaces) }
            // 紧挨着下一条时间行的纯数字，是下一条的序号。
            if n + 1 < marks.count, let last = body.last, !last.isEmpty, last.allSatisfy(\.isNumber) { body.removeLast() }
            return cue(start, end, body.filter { !$0.isEmpty }.joined(separator: "\n"))
        }
    }

    // MARK: ASS

    static func parseASS(_ text: String) -> [SubtitleCue] {
        var inEvents = false
        var fields = ["layer", "start", "end", "style", "name", "marginl", "marginr", "marginv", "effect", "text"]
        var cues: [SubtitleCue] = []
        for line in lines(of: text) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inEvents = line.lowercased() == "[events]"; continue }
            guard inEvents, let colon = line.firstIndex(of: ":") else { continue }
            let rest = line[line.index(after: colon)...]
            switch line[..<colon].lowercased() {
            case "format": fields = rest.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            case "dialogue":
                // 正文排在最后，里面可以有逗号。
                let parts = rest.split(separator: ",", maxSplits: max(0, fields.count - 1), omittingEmptySubsequences: false).map(String.init)
                guard parts.count == fields.count, let s = fields.firstIndex(of: "start"), let e = fields.firstIndex(of: "end"), fields.last == "text",
                      let start = seconds(parts[s]), let end = seconds(parts[e]), end > start,
                      // `\p1` 后面是画图形的坐标，不是字。
                      parts.last!.range(of: #"\{[^}]*\\p[1-9]"#, options: .regularExpression) == nil else { continue }
                let body = parts.last!.replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\h", with: " ")
                if let c = cue(start, end, body) { cues.append(c) }
            default: break
            }
        }
        return cues
    }

    // MARK: 共用

    /// `00:01:02,345`、`0:01:02.34`、`01:02.345`，后面跟着坐标也没关系。
    static func seconds(_ text: String) -> Double? {
        guard let clock = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let parts = clock.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for p in parts {
            guard let p, p >= 0, p.isFinite else { return nil }
            total = total * 60 + p
        }
        return total
    }

    private static func cue(_ start: Double, _ end: Double, _ raw: String) -> SubtitleCue? {
        var text = raw, isTop = false
        if text.contains("{") {
            isTop = text.range(of: #"\{[^}]*\\an[789]"#, options: .regularExpression) != nil
            text = text.replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
        }
        if text.contains("<") { text = text.replacingOccurrences(of: #"</?[A-Za-z][^>]*>"#, with: "", options: .regularExpression) }
        text = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : SubtitleCue(start: start, end: end, text: text, isTop: isTop)
    }
}

// MARK: 和视频放在一起的字幕文件

public enum SubtitleFiles {
    static let extensions: Set<String> = ["srt", "ass", "ssa"]

    /// 只列目录，不写入。
    public static func beside(_ video: URL) -> [(option: TrackOption, url: URL)] {
        let folder = video.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return match(video: video.lastPathComponent, in: names).map { ($0.option, folder.appendingPathComponent($0.name)) }
    }

    /// 认 `片名.srt` 和 `片名.zh.srt` 两种写法。
    static func match(video: String, in names: [String]) -> [(option: TrackOption, name: String)] {
        func stem(_ name: String) -> String { (name as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping.lowercased() }
        func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
        let own = stem(video)
        let videos = names.filter { LibraryScanner.playableExtensions.contains(ext($0)) && !$0.hasPrefix(".") }.map(stem)

        var found: [(option: TrackOption, name: String)] = []
        for name in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where extensions.contains(ext(name)) && !name.hasPrefix(".") {
            let s = stem(name)
            guard s == own || s.hasPrefix(own + ".") else { continue }
            // “片名.mp4”和“片名.下.mp4”放在一起时，“片名.下.srt”是后者的。
            if videos.contains(where: { $0.count > own.count && (s == $0 || s.hasPrefix($0 + ".")) }) { continue }
            let (language, title) = describe(String(s.dropFirst(own.count + 1)))
            found.append((TrackOption(kind: .file, language: language, title: title), name))
        }
        // 同一种语言有两份时，用格式区分。
        let titles = found.map(\.option.title)
        for i in found.indices where titles.filter({ $0 == titles[i] }).count > 1 { found[i].option.title += " " + ext(found[i].name).uppercased() }
        return found
    }

    private static let languages: [(tags: Set<String>, code: String, title: String)] = [
        (["chs&eng", "chs&en", "zh&en", "zh-en", "chs-eng", "简英", "中英", "双语", "简体&英文"], "zh-Hans", "中英双语"),
        (["zh", "zh-cn", "zh-hans", "zh_cn", "chs", "sc", "gb", "chi", "zho", "chinese", "简体", "简中", "简体中文", "中文"], "zh-Hans", "简体中文"),
        (["zh-tw", "zh-hk", "zh-hant", "zh_tw", "cht", "tc", "big5", "繁体", "繁中", "繁體", "繁体中文", "繁體中文"], "zh-Hant", "繁体中文"),
        (["en", "eng", "en-us", "en-gb", "english", "英文"], "en", "英文"),
        (["ja", "jp", "jpn", "japanese", "日文"], "ja", "日文"),
        (["ko", "kr", "kor", "korean", "韩文"], "ko", "韩文"),
    ]

    /// 视频里的中文有 `chi`、`zh`、`zh-CN` 好几种写法，统一成一种才对得上。
    static func languageCode(_ tag: String) -> String { languages.first { $0.tags.contains(tag.lowercased()) }?.code ?? tag }

    private static func describe(_ tag: String) -> (language: String?, title: String) {
        for l in languages where l.tags.contains(tag) { return (l.code, l.title) }
        for part in tag.split(separator: ".") {
            for l in languages where l.tags.contains(String(part)) { return (l.code, l.title) }
        }
        return (nil, tag.isEmpty ? "外挂字幕" : tag)
    }
}

// MARK: 选了哪条

/// 播放器里可以选的一条字幕或音轨。
public struct TrackOption: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case off, embedded, file }
    public var kind: Kind
    public var language: String?
    /// 界面上显示的名字，同一个列表里不重复。
    public var title: String
    public var id: String { kind.rawValue + ":" + title }

    public init(kind: Kind, language: String?, title: String) {
        self.kind = kind
        self.language = language.map(SubtitleFiles.languageCode)
        self.title = title
    }

    public static let off = TrackOption(kind: .off, language: nil, title: "关")

    /// 重名的后面加上 2、3。
    public static func numbered(_ options: [TrackOption]) -> [TrackOption] {
        var count: [String: Int] = [:]
        return options.map { o in
            let n = count[o.title, default: 0] + 1
            count[o.title] = n
            var o = o
            if n > 1 { o.title += " \(n)" }
            return o
        }
    }

    /// 换了一集以后找同一条：先找一模一样的，再找同一种语言的。
    static func pick(_ saved: TrackOption?, from options: [TrackOption]) -> TrackOption? {
        guard let saved else { return nil }
        return options.first { $0.id == saved.id && $0.language == saved.language } ?? options.first { $0.language != nil && $0.language == saved.language }
    }
}

/// 一部剧或一部电影上次选的音轨和字幕，没选过的是 nil。
public struct TrackChoice: Codable, Equatable, Sendable {
    public var audio: TrackOption?
    public var subtitle: TrackOption?
    public init(audio: TrackOption? = nil, subtitle: TrackOption? = nil) { self.audio = audio; self.subtitle = subtitle }

    public func audio(from options: [TrackOption]) -> TrackOption? { TrackOption.pick(audio, from: options) }

    /// 没选过时，有外挂字幕就用外挂字幕，中文优先。返回 nil 表示交给系统决定。
    public func subtitle(from options: [TrackOption]) -> TrackOption? {
        if subtitle?.kind == .off { return .off }
        if let same = TrackOption.pick(subtitle, from: options) { return same }
        let files = options.filter { $0.kind == .file }
        return files.first { $0.language == "zh-Hans" } ?? files.first { $0.language == nil } ?? files.first
    }
}

public extension AppPaths {
    /// 每部剧选过的字幕和音轨。
    var tracks: URL { root.appendingPathComponent("tracks.json") }
}
