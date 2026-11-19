import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct XMLTVParserTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-11-18 20:00 UTC → window [14:00 on the 18th, 2026-11-20 00:00).
    var now: Date { XMLTVTime.parse("20261118200000")! }

    func fixture(_ name: String, _ ext: String = "xml") throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    @Test func parsesChannelsAndProgrammes() throws {
        let guide = try XMLTVParser.parse(fileURL: fixture("xmltv-basic"), window: .around(now: now, calendar: utc))
        #expect(guide.channels.map(\.id) == ["espn.us", "cnn.us"])
        #expect(guide.channels[0].displayNames == ["ESPN", "ESPN HD"])
        #expect(guide.channels[0].iconURL == URL(string: "http://logo.example.com/espn.png"))
        #expect(guide.channels[1].iconURL == nil)
        let first = try #require(guide.programmes.first)
        #expect(first.guideChannelID == "espn.us")
        #expect(first.title == "NBA: Lakers at Celtics")
        #expect(first.subtitle == "Regular Season")
        #expect(first.summary == "Lakers visit Boston. Tip-off at seven.")
        #expect(first.categories == ["Sports", "Basketball"])
        #expect(first.stop.timeIntervalSince(first.start) == 3 * 3600)
    }

    @Test func windowDropsOutsideProgrammes() throws {
        let guide = try XMLTVParser.parse(fileURL: fixture("xmltv-basic"), window: .around(now: now, calendar: utc))
        #expect(guide.programmes.map(\.title) == ["NBA: Lakers at Celtics", "Overlaps Window Start", "No Stop"])
    }

    @Test func missingStopDefaultsToOneHour() throws {
        let guide = try XMLTVParser.parse(fileURL: fixture("xmltv-basic"), window: .around(now: now, calendar: utc))
        let noStop = try #require(guide.programmes.first { $0.title == "No Stop" })
        #expect(noStop.stop.timeIntervalSince(noStop.start) == 3600)
    }

    @Test func offsetsApplied() throws {
        let guide = try XMLTVParser.parse(fileURL: fixture("xmltv-offsets"), window: .around(now: now, calendar: utc))
        #expect(guide.programmes.count == 2)
        #expect(guide.programmes[0].start == XMLTVTime.parse("20261118193000 +0000"))
        #expect(guide.programmes[1].start == XMLTVTime.parse("20261118193000 +0000"))
    }

    @Test func truncatedFileReturnsPartial() throws {
        let guide = try XMLTVParser.parse(fileURL: fixture("xmltv-broken"), window: .around(now: now, calendar: utc))
        #expect(guide.programmes.map(\.title) == ["First", "Second"])
        #expect(guide.channels.map(\.id) == ["a"])
    }

    @Test func notXMLTVThrows() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, text) in [("html", "<html><body>Login</body></html>"), ("text", "#EXTM3U\nhttp://x"), ("nonsense", "<tv><channel")] {
            let url = dir.appending(path: name)
            try Data(text.utf8).write(to: url)
            #expect(throws: SourceProblem.guideUnreadable) {
                try XMLTVParser.parse(fileURL: url, window: .around(now: now, calendar: utc))
            }
        }
    }

    @Test func guideWindowAcrossDST() throws {
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        let nowDate = try #require(ny.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12)))
        let window = GuideWindow.around(now: nowDate, calendar: ny)
        #expect(window.end == ny.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 0)))
        #expect(window.start == nowDate.addingTimeInterval(-6 * 3600))
    }

    @Test func overlapIsHalfOpen() {
        let start = Date(timeIntervalSince1970: 1000)
        let window = GuideWindow(start: start, end: start.addingTimeInterval(1000))
        #expect(window.contains(start: start.addingTimeInterval(-100), stop: start.addingTimeInterval(1)))
        #expect(!window.contains(start: start.addingTimeInterval(-100), stop: start))
        #expect(!window.contains(start: window.end, stop: window.end.addingTimeInterval(60)))
    }

    #if os(macOS)
    @Test func sixtyThousandProgrammesGzip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let window = GuideWindow.around(now: now, calendar: utc)
        let base = try #require(XMLTVTime.parse("20261117000000"))   // generation starts a day before the window
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<tv>\n"
        for c in 0..<600 { xml += "<channel id=\"ch\(c)\"><display-name>Channel \(c)</display-name></channel>\n" }
        var expected = 0
        for c in 0..<600 {
            for p in 0..<100 {
                let start = base.addingTimeInterval(Double(p) * 3000 + Double(c))
                let stop = start.addingTimeInterval(3000)
                if window.contains(start: start, stop: stop) { expected += 1 }
                xml += "<programme start=\"\(stamp(start))\" stop=\"\(stamp(stop))\" channel=\"ch\(c)\"><title>Show \(c)-\(p)</title><desc>Filler description text for programme \(p).</desc><category>Sports</category></programme>\n"
            }
        }
        xml += "</tv>\n"
        let plain = dir.appending(path: "guide.xml")
        try Data(xml.utf8).write(to: plain)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/gzip")
        process.arguments = ["-n", plain.path(percentEncoded: false)]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)

        let clock = ContinuousClock()
        let started = clock.now
        let inflated = dir.appending(path: "inflated.xml")
        try GzipInflater.inflate(fileURL: dir.appending(path: "guide.xml.gz"), to: inflated)
        let guide = try XMLTVParser.parse(fileURL: inflated, window: window)
        print("60k programmes inflate+parse: \(clock.now - started)")
        #expect(guide.channels.count == 600)
        #expect(expected > 0 && expected < 60_000)
        #expect(guide.programmes.count == expected)
    }

    private func stamp(_ date: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02d%02d%02d%02d +0000", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }
    #endif
}
