import Foundation

extension MediaInfo {
    /// 片名下面的小标签，例如 4K、HDR、5.1。立体声和单声道太常见，不占地方。
    public var badges: [String] {
        let dolby = videoCodec == "杜比视界"
        let surround = audioChannels == 8 ? "7.1" : audioChannels == 6 ? "5.1" : nil
        return [resolutionLabel, dolby ? videoCodec : isHDR ? "HDR" : nil, surround].compactMap { $0 }
    }

    /// 标签上放不下的细节：编码、声道、封装格式。
    public func details(fileExtension: String) -> [String] {
        [videoCodec, audioLabel ?? "", fileExtension.uppercased()].filter { !$0.isEmpty }
    }
}

extension Series {
    /// 选季用的顺序：正片在前，特别篇在最后。
    public var pickerSeasons: [Season] { seasons.filter { $0.number != 0 } + seasons.filter { $0.number == 0 } }

    /// 例如 “2 季 24 集”。特别篇不算一季，只有一季时不写季数。
    public var countLabel: String {
        let regular = seasons.filter { $0.number != 0 }.count
        return (regular > 1 ? "\(regular) 季 " : "") + "\(allEpisodes.count) 集"
    }
}

public enum PlayPrompt {
    /// 主按钮上的字：播放、继续、重新播放，剧集后面带上是哪一集。
    public static func text(progress: WatchProgress?, episode: String? = nil) -> String {
        let verb = progress?.isInProgress == true ? "继续" : progress?.watched == true ? "重新播放" : "播放"
        return [verb, episode].compactMap { $0 }.joined(separator: " ")
    }
}

public enum Columns {
    /// 按顺序分成几列，先排满第一列。前面的列最多多一个。
    public static func split<T>(_ items: [T], into count: Int) -> [[T]] {
        guard count > 1, items.count > 1 else { return items.isEmpty ? [] : [items] }
        let perColumn = (items.count + count - 1) / count
        return stride(from: 0, to: items.count, by: perColumn).map { Array(items[$0..<min(items.count, $0 + perColumn)]) }
    }
}
