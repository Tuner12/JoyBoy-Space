import Foundation

/// 浏览时记住的东西：每个分类选的排序，和最近搜过的词。
public struct BrowseMemory: Codable, Equatable, Sendable {
    public static let limit = 8

    /// 以分类的名字为键。默认排序不用存。
    private var sorts: [String: ShelfSort] = [:]
    /// 最近的在前。
    public private(set) var searches: [String] = []

    public init() {}

    /// 某一项认不出来时只丢掉那一项。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sorts = (try c.decodeIfPresent([String: String].self, forKey: .sorts) ?? [:]).compactMapValues(ShelfSort.init(rawValue:))
        searches = Array((try c.decodeIfPresent([String].self, forKey: .searches) ?? []).prefix(Self.limit))
    }

    public subscript(sort category: Category) -> ShelfSort {
        get { sorts[category.rawValue] ?? .standard }
        set { sorts[category.rawValue] = newValue == .standard ? nil : newValue }
    }

    /// 搜过的再搜一次就提到最前，只有大小写或繁简不同的算同一个。
    public mutating func remember(_ query: String) {
        let text = query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !SearchText.plain(text).isEmpty else { return }
        forget(text)
        searches = Array(([text] + searches).prefix(Self.limit))
    }

    public mutating func forget(_ query: String) {
        let key = SearchText.plain(query)
        searches.removeAll { SearchText.plain($0) == key }
    }

    public mutating func forgetAll() { searches = [] }
}

extension AppPaths {
    /// 排序和最近搜索，删掉只是恢复默认。
    public var browse: URL { root.appendingPathComponent("browse.json") }
}
