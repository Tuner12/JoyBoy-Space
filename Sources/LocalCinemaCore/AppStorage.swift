import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var libraryPath: String?
    public var autoPlayNext = true
    public var autoFullScreen = true
    /// 滑杆的位置。文件里存的是换算后的真正输出，和旧版一样，所以旧设置读进来响度不变，存多少次都不会走样。
    public var volume: Double = 1
    /// 进度条右边显示几点放完，而不是还剩多久。
    public var showsEndTime = false
    public var boostsDialogue = false
    public var evensLoudness = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        libraryPath = try c.decodeIfPresent(String.self, forKey: .libraryPath)
        autoPlayNext = try c.decodeIfPresent(Bool.self, forKey: .autoPlayNext) ?? true
        autoFullScreen = try c.decodeIfPresent(Bool.self, forKey: .autoFullScreen) ?? true
        volume = try c.decodeIfPresent(Double.self, forKey: .volume).map(VolumeCurve.slider) ?? 1
        showsEndTime = try c.decodeIfPresent(Bool.self, forKey: .showsEndTime) ?? false
        boostsDialogue = try c.decodeIfPresent(Bool.self, forKey: .boostsDialogue) ?? false
        evensLoudness = try c.decodeIfPresent(Bool.self, forKey: .evensLoudness) ?? false
    }

    private enum CodingKeys: String, CodingKey { case libraryPath, autoPlayNext, autoFullScreen, volume, showsEndTime, boostsDialogue, evensLoudness }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(libraryPath, forKey: .libraryPath)
        try c.encode(autoPlayNext, forKey: .autoPlayNext)
        try c.encode(autoFullScreen, forKey: .autoFullScreen)
        try c.encode(VolumeCurve.output(forSlider: volume), forKey: .volume)
        try c.encode(showsEndTime, forKey: .showsEndTime)
        try c.encode(boostsDialogue, forKey: .boostsDialogue)
        try c.encode(evensLoudness, forKey: .evensLoudness)
    }
}

/// 所有本机数据都放在同一个文件夹里，片库硬盘上什么都不写。
public struct AppPaths: Sendable {
    public let root: URL
    /// 软件自带的片单、图片和资料，结构和数据文件夹一样，只读。
    public let bundled: URL?
    public init(root: URL, bundled: URL? = nil) { self.root = root; self.bundled = bundled }

    public static var standard: AppPaths {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AppPaths(root: base.appendingPathComponent("JoyBoy Space", isDirectory: true), bundled: builtIn)
    }

    public static var builtIn: URL? { Bundle.main.resourceURL?.appendingPathComponent("library", isDirectory: true) }

    public var settings: URL { root.appendingPathComponent("settings.json") }
    public var progress: URL { root.appendingPathComponent("progress.json") }
    /// 上次扫描的结果，硬盘没插时仍能看到片库。
    public var libraryIndex: URL { root.appendingPathComponent("library.json") }
    public var notes: URL { root.appendingPathComponent("notes.json") }
    /// 片单和它的图片要成套用：自己用 scripts/build-catalog.py 生成过，就全用自己的，否则全用自带的。软件不改它们。
    private var catalogBase: URL {
        guard let bundled, !FileManager.default.fileExists(atPath: root.appendingPathComponent("catalog.json").path) else { return root }
        return bundled
    }
    public var catalog: URL { catalogBase.appendingPathComponent("catalog.json") }
    /// 用户在软件里点亮或取消的收藏。
    public var favorites: URL { root.appendingPathComponent("favorites.json") }
    /// 想看、在看、看完的标记，不要删。
    public var marks: URL { root.appendingPathComponent("marks.json") }
    public var catalogArt: URL { catalogBase.appendingPathComponent("artwork/catalog", isDirectory: true) }
    public var mediaInfo: URL { root.appendingPathComponent("media-info.json") }
    /// 自动生成的缩略图和封面，删掉会重新生成。
    public var generatedArt: URL { root.appendingPathComponent("artwork/generated", isDirectory: true) }
    /// 用户拖进来的海报，不要删。
    public var customArt: URL { root.appendingPathComponent("artwork/custom", isDirectory: true) }
    public var bundledArt: URL? { bundled?.appendingPathComponent("artwork/custom", isDirectory: true) }
    public var bundledNotes: URL? { bundled?.appendingPathComponent("notes.json") }
}

public enum JSONFile {
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// 读用户自己攒下来的数据。文件坏了就改名留着，否则下次保存会把它盖掉。
    public static func loadKeeping<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(T.self, from: data) { return value }
        try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json"))
        return nil
    }

    public static func save<T: Encodable>(_ value: T, to url: URL) {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? e.encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
