import Foundation

/// 截图存到哪里。
public enum FrameFolder {
    /// 平时在“图片”里。片库只能读，“图片”刚好在片库里面时，改存到软件自己的数据文件夹。
    public static func pick(pictures: URL, library: URL, data: URL) -> URL {
        let folder = pictures.appendingPathComponent("JoyBoy Space", isDirectory: true)
        return contains(library, folder) ? data.appendingPathComponent("frames", isDirectory: true) : folder
    }

    /// 按文件本身比较，不看路径写法：大小写不同、中间有替身都认得出来。
    static func contains(_ outer: URL, _ inner: URL) -> Bool {
        var at = inner.standardizedFileURL
        // 还没建的文件夹会建在最近的那个已有文件夹里。
        while !FileManager.default.fileExists(atPath: at.path), at.path != "/" { at = at.deletingLastPathComponent() }
        at = at.resolvingSymlinksInPath()
        guard let target = identity(outer.resolvingSymlinksInPath()) else { return false }
        while true {
            if let here = identity(at), here.isEqual(target) { return true }
            if at.path == "/" { return false }
            at = at.deletingLastPathComponent()
        }
    }

    private static func identity(_ url: URL) -> (any NSObjectProtocol)? { try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier }
}
