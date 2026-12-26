import XCTest
@testable import LocalCinemaCore

final class SubtitlesTests: XCTestCase {
    private let srt = "1\n00:00:01,000 --> 00:00:02,500\n你好，哈利\n\n2\n00:00:03,000 --> 00:00:04,000\n<i>第二句</i>\n下一行\n"

    func testEncodings() throws {
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        var samples: [(String, Data)] = [("UTF-8", Data(srt.utf8)), ("UTF-8 BOM", Data([0xEF, 0xBB, 0xBF]) + Data(srt.utf8)), ("GBK", try XCTUnwrap(srt.data(using: gbk)))]
        samples += [("UTF-16 LE", srt.data(using: .utf16LittleEndian)!), ("UTF-16 BE", srt.data(using: .utf16BigEndian)!)]
        samples += [("UTF-16 LE BOM", Data([0xFF, 0xFE]) + srt.data(using: .utf16LittleEndian)!), ("UTF-16 BE BOM", Data([0xFE, 0xFF]) + srt.data(using: .utf16BigEndian)!)]
        for (name, data) in samples {
            let s = try XCTUnwrap(Subtitles(data: data, fileExtension: "srt"), name)
            XCTAssertEqual(s.cues.map(\.text), ["你好，哈利", "第二句\n下一行"], name)
        }
    }

    func testMostlyValidUTF8IsNotReadAsGBK() {
        var data = Data(String(repeating: srt, count: 5).utf8)
        data.append(0xE4)
        XCTAssertEqual(Subtitles(data: data, fileExtension: "srt")?.cues.first?.text, "你好，哈利")
    }

    func testNothingUsefulGivesNil() {
        XCTAssertNil(Subtitles(data: Data(), fileExtension: "srt"))
        XCTAssertNil(Subtitles(data: Data("随便写的".utf8), fileExtension: "srt"))
        XCTAssertNil(Subtitles(data: Data([0xFF, 0xFE, 0x31]), fileExtension: "ass"))
    }

    func testMessySRT() {
        let text = "00:01,5 --> 00:03.250 X1:10 X2:20\r\n没有序号\r\n2\r\n00:00:04,000 --> 00:00:05,000\r\n1984\r\n\r\n\r\n3\r\n00:00:09,000 --> 00:00:08,000\r\n时间反了\r\n4\r\n1:00:00,000 --> 1:00:01,000\r\n{\\an8}上方 <font color=\"#fff\">3 < 5</font>"
        XCTAssertEqual(Subtitles.parseSRT(text), [
            SubtitleCue(start: 1.5, end: 3.25, text: "没有序号"),
            SubtitleCue(start: 4, end: 5, text: "1984"),
            SubtitleCue(start: 3600, end: 3601, text: "上方 3 < 5", isTop: true),
        ])
    }

    func testASS() {
        let text = """
        [Script Info]
        Title: 测试
        [V4+ Styles]
        Format: Name, Fontname, Fontsize
        Style: Default,方正黑体,20
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Comment: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,不显示
        Dialogue: 0,0:00:01.00,0:00:02.50,Default,,0,0,0,,{\\fad(200,200)\\b1}逗号, 也在正文里\\N{\\fs14}Second, line
        Dialogue: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,{\\p1}m 0 0 l 100 0{\\p0}
        Dialogue: 1,0:00:05.00,0:00:06.00,Sign,,0,0,0,,{\\an8\\pos(10,20)}霍格沃茨
        """
        XCTAssertEqual(Subtitles.parseASS(text), [
            SubtitleCue(start: 1, end: 2.5, text: "逗号, 也在正文里\nSecond, line"),
            SubtitleCue(start: 5, end: 6, text: "霍格沃茨", isTop: true),
        ])
    }

    func testActiveCues() {
        func c(_ a: Double, _ b: Double, _ t: String) -> SubtitleCue { SubtitleCue(start: a, end: b, text: t) }
        let s = Subtitles(cues: [c(10, 12, "丙"), c(0, 30, "长"), c(1, 2, "甲"), c(1, 2, "甲"), c(2, 3, "乙")])
        func at(_ t: Double) -> [String] { s.active(at: t).map(\.text) }
        XCTAssertEqual(at(-1), [])
        XCTAssertEqual(at(1), ["长", "甲"], "叠了两层的只显示一份")
        XCTAssertEqual(at(2), ["长", "乙"], "结束的那一刻就换下一句")
        XCTAssertEqual(at(11), ["长", "丙"])
        XCTAssertEqual(at(20), ["长"])
        XCTAssertEqual(at(30), [])
        XCTAssertEqual(Subtitles(cues: []).active(at: 1), [])
    }

    func testFindsFilesBesideTheVideo() {
        let names = ["剧 S01E01.mp4", "剧 S01E01.srt", "剧 S01E01.CHS.ass", "剧 S01E01.zh.srt", "剧 S01E01.eng.srt", "._剧 S01E01.srt", "剧 S01E02.srt", "剧 S01E01.jpg", "剧 S01E01.下.mp4", "剧 S01E01.下.srt", "剧 S01E011.srt"]
        let found = SubtitleFiles.match(video: "剧 S01E01.mp4", in: names)
        XCTAssertEqual(Set(found.map(\.name)), ["剧 S01E01.srt", "剧 S01E01.CHS.ass", "剧 S01E01.zh.srt", "剧 S01E01.eng.srt"])
        let titles = Dictionary(uniqueKeysWithValues: found.map { ($0.name, $0.option.title) })
        XCTAssertEqual(titles["剧 S01E01.srt"], "外挂字幕")
        XCTAssertEqual(titles["剧 S01E01.CHS.ass"], "简体中文 ASS")
        XCTAssertEqual(titles["剧 S01E01.zh.srt"], "简体中文 SRT")
        XCTAssertEqual(titles["剧 S01E01.eng.srt"], "英文")
        XCTAssertEqual(SubtitleFiles.match(video: "剧 S01E01.下.mp4", in: names).map(\.name), ["剧 S01E01.下.srt"])
        // 硬盘上的中文名有时是拆开的写法。
        XCTAssertEqual(SubtitleFiles.match(video: "é.mp4", in: ["e\u{301}.srt"]).count, 1)
    }

    func testRemembersChoiceAcrossEpisodes() {
        let zh = TrackOption(kind: .embedded, language: "zh-Hans", title: "中文"), en = TrackOption(kind: .embedded, language: "en", title: "英语"), en2 = TrackOption(kind: .embedded, language: "en", title: "英语 2")
        let file = TrackOption(kind: .file, language: "zh-Hans", title: "简体中文"), plain = TrackOption(kind: .file, language: nil, title: "外挂字幕")
        XCTAssertEqual(TrackChoice(audio: en2).audio(from: [zh, en, en2]), en2)
        XCTAssertEqual(TrackChoice(audio: en2).audio(from: [zh, en]), en, "没有一样的就用同一种语言")
        XCTAssertNil(TrackChoice(audio: en).audio(from: [zh]))
        XCTAssertNil(TrackChoice().audio(from: [zh, en]))

        XCTAssertNil(TrackChoice().subtitle(from: [zh, en]), "没有外挂字幕时交给系统决定")
        XCTAssertEqual(TrackChoice().subtitle(from: [zh, plain, file]), file)
        XCTAssertEqual(TrackChoice(subtitle: .off).subtitle(from: [file]), .off)
        XCTAssertEqual(TrackChoice(subtitle: zh).subtitle(from: [en, file]), file)
        XCTAssertEqual(TrackChoice(subtitle: plain).subtitle(from: [file, plain]), plain)
        XCTAssertEqual(TrackOption(kind: .embedded, language: "chi", title: "中文").language, "zh-Hans")
        XCTAssertEqual(TrackOption(kind: .embedded, language: "fr", title: "法语").language, "fr")
        XCTAssertEqual(TrackOption.numbered([en, zh, en, en]).map(\.title), ["英语", "中文", "英语 2", "英语 3"])
    }
}
