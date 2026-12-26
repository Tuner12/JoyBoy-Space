import Foundation

/// 截图的文件名，例如“哈利·波特 S1E1 25.00.png”。
public enum FrameName {
    public static func make(title: String, episode: String?, seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let time = s >= 3600 ? String(format: "%d.%02d.%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d.%02d", s / 60, s % 60)
        // 斜杠和冒号不能出现在文件名里，开头的点会变成隐藏文件。
        let name = [title, episode, time].compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return String(name.drop { $0 == "." }) + ".png"
    }

    /// 同一秒存过了，就在后面加 2、3。
    public static func free(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
