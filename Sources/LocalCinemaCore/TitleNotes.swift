import Foundation

/// 一部片子的文字资料：用户自己填的，或者从本机 Jellyfin 复制来的。软件不联网获取。
public struct TitleNotes: Codable, Equatable, Sendable {
    public var overview: String?
    public var genres: String?
    /// 分级，例如 TV-PG。
    public var certificate: String?
    public var ratings: Ratings?
    public var cast: [Person]?

    public init(overview: String? = nil, genres: String? = nil, certificate: String? = nil, ratings: Ratings? = nil, cast: [Person]? = nil) {
        self.overview = overview
        self.genres = genres
        self.certificate = certificate
        self.ratings = ratings
        self.cast = cast
    }

    public var isEmpty: Bool {
        [overview, genres, certificate].allSatisfy { ($0 ?? "").isEmpty } && (ratings?.isEmpty ?? true) && (cast ?? []).isEmpty
    }
}

/// 各家评分。烂番茄是百分制，其余是十分制。
public struct Ratings: Codable, Equatable, Sendable {
    /// Jellyfin 里存的综合评分。
    public var community: Double?
    public var douban: Double?
    public var imdb: Double?
    public var rottenTomatoes: Double?

    public init(community: Double? = nil, douban: Double? = nil, imdb: Double? = nil, rottenTomatoes: Double? = nil) {
        self.community = community
        self.douban = douban
        self.imdb = imdb
        self.rottenTomatoes = rottenTomatoes
    }

    public var isEmpty: Bool { self == Ratings() }

    /// 有分数的几家，按显示顺序排好。
    public var entries: [(source: String, score: String)] {
        [("豆瓣", douban.map(Self.outOfTen)), ("IMDb", imdb.map(Self.outOfTen)), ("烂番茄", rottenTomatoes.map { "\(Int($0.rounded()))%" }), ("社区评分", community.map(Self.outOfTen))]
            .compactMap { source, score in score.map { (source, $0) } }
    }

    public static func outOfTen(_ value: Double) -> String { String(format: "%.1f", value) }

    /// 读用户手填的分数，允许带 % 和“/10”。超出范围或不是数字时返回 nil。
    public static func parse(_ text: String, max: Double) -> Double? {
        let number = text.replacingOccurrences(of: "％", with: "%").replacingOccurrences(of: "。", with: ".")
            .split(separator: "/", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard let value = Double(number.trimmingCharacters(in: CharacterSet(charactersIn: " %分"))), value > 0, value <= max else { return nil }
        return value
    }
}

public struct Person: Codable, Hashable, Sendable {
    public enum Job: String, Codable, Sendable {
        case actor, guest, creator, director, writer, producer, other

        /// 认不出的职务归到“其他”，不能因为一个人让整份资料都读不出来。
        public init(from decoder: Decoder) throws {
            self = Job(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }

        public var label: String {
            switch self {
            case .actor: return "演员"
            case .guest: return "客串"
            case .creator: return "主创"
            case .director: return "导演"
            case .writer: return "编剧"
            case .producer: return "制片人"
            case .other: return "剧组"
            }
        }
    }

    public var name: String
    /// 饰演的角色，幕后人员没有。
    public var role: String?
    public var jobs: [Job]
    public var bio: String?
    /// 参与了哪几集，存单集的 id。电影没有。
    public var episodes: [String]?

    public init(name: String, role: String? = nil, jobs: [Job], bio: String? = nil, episodes: [String]? = nil) {
        self.name = name
        self.role = role
        self.jobs = jobs
        self.bio = bio
        self.episodes = episodes
    }

    /// 名字下面那行小字：演员写角色名，幕后写职务。
    public var caption: String {
        if let role, !role.isEmpty { return role }
        return jobs.map(\.label).joined(separator: "、")
    }
}
