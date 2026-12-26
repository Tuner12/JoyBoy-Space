import LocalCinemaCore
import SwiftUI

/// 每个分类选的排序和最近搜索，存在本机。
@MainActor
final class BrowseStore: ObservableObject {
    static let shared = BrowseStore(url: AppModel.shared.paths.browse)

    private let url: URL
    @Published var memory: BrowseMemory { didSet { if memory != oldValue { JSONFile.save(memory, to: url) } } }

    init(url: URL) {
        self.url = url
        memory = JSONFile.load(BrowseMemory.self, from: url) ?? BrowseMemory()
    }

    /// 什么都没找到的词不记。
    func remember(_ typed: TypedQuery) { if !typed.isBlank, typed.hasResults { memory.remember(typed.text) } }
}

/// 搜索框里的字。单独放，打字时首页和海报墙不用跟着重画。
@MainActor
final class TypedQuery: ObservableObject {
    @Published var text = ""
    /// 正在显示的这次搜索有没有找到东西。
    var hasResults = false
    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }
}

/// 只记最近一次的结果。输入没变时，页面重画多少次都不用重新筛选和排序。
@MainActor
final class Memo<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?
    func callAsFunction(_ key: Key, _ make: () -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = make()
        last = (key, value)
        return value
    }
}

extension AppModel {
    /// 影剧才有标记，专辑没有。
    func sortFacts(for item: ShelfItem) -> ShelfSort.Facts {
        let ratings = notes[item.id]?.ratings
        return ShelfSort.Facts(rating: ratings?.imdb ?? item.entry?.imdb ?? ratings?.overall,
                               markedAt: item.category == .music ? nil : WatchState.changedAt(item, progress: progress, mark: marks[item.id]))
    }
}
