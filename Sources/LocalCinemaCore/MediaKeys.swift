/// 键盘和耳机上的媒体键，哪几个能按。
public struct MediaKeys: Equatable, Sendable {
    public var next: Bool
    public var previous: Bool
    /// 控制中心里拖进度。
    public var seek: Bool

    /// 归影片时，电影没有上一集和下一集。
    public static func film(hasNext: Bool, hasPrevious: Bool) -> MediaKeys { MediaKeys(next: hasNext, previous: hasPrevious, seek: true) }
    /// 归音乐时，切歌的键总能按：第一首往前是回到开头，最后一首往后是放完。
    public static let music = MediaKeys(next: true, previous: true, seek: false)
}
