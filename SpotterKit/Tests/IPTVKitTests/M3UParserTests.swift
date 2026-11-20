import Foundation
import Testing
import SpotterModels
import SpotterNetworking
@testable import IPTVKit

@Suite struct M3UParserTests {
    let sourceID = SourceID.new()

    func fixture(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "m3u", subdirectory: "Fixtures"))
    }

    func tempFile(_ data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "list.m3u")
        try data.write(to: url)
        return url
    }

    @Test func parsesBasicPlaylist() throws {
        let list = try M3UParser.parse(fileURL: fixture("m3u-basic"), sourceID: sourceID)
        #expect(list.guideURLs == [URL(string: "http://guide.example.com/epg.xml.gz")!])
        #expect(list.channels.map(\.name) == ["US: ESPN HD", "ESPN2", "CNN"])
        #expect(list.channels.map(\.group) == ["Sports", "Sports", "News"])
        #expect(list.channels.map(\.number) == [101, 102, nil])
        #expect(list.channels[0].logoURL == URL(string: "http://logo.example.com/espn.png"))
        #expect(list.channels[1].logoURL == nil)
        #expect(list.channels[2].tvgID == nil)
        #expect(list.channels[0].normalizedName == "espn")
        #expect(list.channels[0].quality == .hd)
        #expect(list.channels[0].tvgName == "ESPN HD")
        #expect(list.channels[0].streamURL.absoluteString == "http://tv.example.com:8080/live/user/pass/1001.ts")
        #expect(list.channels[0].id == ChannelID(sourceID: sourceID, key: "espn.us|us-espn-hd"))
    }

    @Test func messyPlaylist() throws {
        let list = try M3UParser.parse(fileURL: fixture("m3u-messy"), sourceID: sourceID)
        #expect(list.guideURLs.isEmpty)
        #expect(list.channels.map(\.name) == ["Unquoted Net", "Single Quoted", "ESPN, East", "Grouped By Ext", "WWE Raw"])
        let c = list.channels
        #expect(c[0].tvgID == "unq.us")
        #expect(c[0].group == "Sports")
        #expect(c[0].number == 7)
        #expect(c[1].tvgID == "sq.us")
        #expect(c[1].tvgName == "Single Q")
        #expect(c[1].group == "Sports")
        #expect(c[2].group == "Sports, Regional")
        #expect(c[3].group == "Extra Group")
        #expect(c[4].streamURL.pathExtension == "m3u8")
        // CRLF must not leak into URLs or names.
        #expect(c.allSatisfy { !$0.streamURL.absoluteString.contains("\r") && !$0.name.contains("\r") })
    }

    @Test func duplicateKeysGetSuffixes() throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 tvg-id="a",ESPN
        http://example.com/1.ts
        #EXTINF:-1 tvg-id="a",ESPN
        http://example.com/2.ts
        #EXTINF:-1 tvg-id="a",ESPN
        http://example.com/3.ts
        """
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.channels.map(\.id.rawValue.lastPathComponentish) == ["a|espn", "a|espn#2", "a|espn#3"])
    }

    @Test func notAPlaylistThrows() throws {
        let url = try tempFile(Data("<html><body>Login</body></html>".utf8))
        #expect(throws: SourceProblem.notAPlaylist) {
            try M3UParser.parse(fileURL: url, sourceID: sourceID)
        }
    }

    @Test func invalidUTF8LineIsReplacedNotFatal() throws {
        var data = Data("#EXTM3U\n#EXTINF:-1,Caf".utf8)
        data.append(0xE9)
        data.append(Data("\nhttp://example.com/1.ts\n#EXTINF:-1,Fine\nhttp://example.com/2.ts\n".utf8))
        let list = try M3UParser.parse(fileURL: tempFile(data), sourceID: sourceID)
        #expect(list.channels.count == 2)
        #expect(list.channels[0].name.contains("\u{FFFD}"))
    }

    @Test func stableKeysDistinguishVariants() throws {
        let text = """
        #EXTINF:-1 tvg-id="espn",ESPN HD
        http://example.com/1.ts
        #EXTINF:-1 tvg-id="espn",ESPN FHD
        http://example.com/2.ts
        """
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.channels[0].id != list.channels[1].id)
    }

    @Test func multipleGuideURLsAreSplit() throws {
        let text = """
        #EXTM3U url-tvg="http://a.example.com/x.xml, not a url ,http://b.example.com/y.xml"
        #EXTINF:-1,One
        http://example.com/1.ts
        """
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.guideURLs.map(\.host) == ["a.example.com", "b.example.com"])
    }

    @Test func unquotedGuideListKeepsAllURLs() throws {
        let text = """
        #EXTM3U x-tvg-url=http://a.example.com/g.xml,http://b.example.com/g.xml.gz tvg-shift=0
        #EXTINF:-1,One
        http://example.com/1.ts
        """
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.guideURLs.map(\.absoluteString) == ["http://a.example.com/g.xml", "http://b.example.com/g.xml.gz"])
    }

    @Test func crlfStraddlingChunkBoundary() throws {
        let head = "#EXTM3U\n#EXTINF:-1,"
        let pad = M3UParser.chunkSize - head.utf8.count - 1   // "\r" is the last byte of chunk 1
        let name = String(repeating: "x", count: pad)
        let text = head + name + "\r\nhttp://example.com/1.ts\r\n"
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.channels.map(\.name) == [name])
        #expect(list.channels[0].streamURL.absoluteString == "http://example.com/1.ts")
    }

    @Test(arguments: ["é", "📺"])
    func multiByteCharacterStraddlingChunkBoundary(_ character: String) throws {
        let head = "#EXTM3U\n#EXTINF:-1,"
        let pad = M3UParser.chunkSize - head.utf8.count - 1   // first byte of the character ends chunk 1
        let name = String(repeating: "x", count: pad) + character + "y"
        let text = head + name + "\nhttp://example.com/1.ts\n"
        let list = try M3UParser.parse(fileURL: tempFile(Data(text.utf8)), sourceID: sourceID)
        #expect(list.channels.map(\.name) == [name])
    }

    @Test func byteStreamMatchesFileParse() async throws {
        let data = try Data(contentsOf: fixture("m3u-messy"))
        let chunks = stride(from: 0, to: data.count, by: 5).map { data[$0..<min($0 + 5, data.count)] }
        let streamed = try await M3UParser.parse(bytes: HTTPByteStream(chunks: chunks), sourceID: sourceID)
        let fromFile = try M3UParser.parse(fileURL: fixture("m3u-messy"), sourceID: sourceID)
        #expect(streamed.channels == fromFile.channels)
        #expect(streamed.guideURLs == fromFile.guideURLs)
    }

    @Test func byteStreamCRLFAndUTF8StraddlingChunks() async throws {
        let text = "#EXTM3U\r\n#EXTINF:-1,Café 📺\r\nhttp://example.com/1.ts\r\n"
        let data = Data(text.utf8)
        let chunks = stride(from: 0, to: data.count, by: 1).map { data[$0..<($0 + 1)] }
        let list = try await M3UParser.parse(bytes: HTTPByteStream(chunks: chunks), sourceID: sourceID)
        #expect(list.channels.map(\.name) == ["Café 📺"])
        #expect(list.channels[0].streamURL.absoluteString == "http://example.com/1.ts")
    }

    @Test func byteStreamHundredThousandChannels() async throws {
        var chunks: [Data] = [Data("#EXTM3U\n".utf8)]
        for batch in 0..<100 {
            var text = ""
            for i in (batch * 1_000)..<((batch + 1) * 1_000) {
                text += "#EXTINF:-1 tvg-id=\"id\(i)\" tvg-name=\"Channel \(i) HD\" group-title=\"Group \(i % 50)\" tvg-chno=\"\(i)\",US: Channel \(i) HD\nhttp://tv.example.com:8080/live/user/pass/\(i).ts\n"
            }
            chunks.append(Data(text.utf8))
        }
        let list = try await M3UParser.parse(bytes: HTTPByteStream(chunks: chunks), sourceID: sourceID)
        #expect(list.channels.count == 100_000)
    }

    @Test func byteStreamFailurePropagates() async {
        let stream = HTTPByteStream(chunks: [Data("#EXTM3U\n".utf8)], failure: URLError(.networkConnectionLost))
        await #expect(throws: URLError.self) { try await M3UParser.parse(bytes: stream, sourceID: sourceID) }
    }

    @Test func hundredThousandChannels() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "big.m3u")
        FileManager.default.createFile(atPath: url.path, contents: Data("#EXTM3U\n".utf8))
        let writer = try FileHandle(forWritingTo: url)
        try writer.seekToEnd()
        for batch in 0..<100 {
            var text = ""
            for i in (batch * 1_000)..<((batch + 1) * 1_000) {
                text += "#EXTINF:-1 tvg-id=\"id\(i)\" tvg-name=\"Channel \(i) HD\" tvg-logo=\"http://logo.example.com/\(i).png\" group-title=\"Group \(i % 50)\" tvg-chno=\"\(i)\",US: Channel \(i) HD\nhttp://tv.example.com:8080/live/user/pass/\(i).ts\n"
            }
            try writer.write(contentsOf: Data(text.utf8))
        }
        try writer.close()
        let clock = ContinuousClock()
        let start = clock.now
        let list = try M3UParser.parse(fileURL: url, sourceID: sourceID)
        print("100k parse took \(clock.now - start)")
        #expect(list.channels.count == 100_000)
    }

    @Test func bytesProgressReportsRunningCount() async throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="Sports",ESPN
        http://tv.example.com/live/u/p/1.ts
        #EXTINF:-1 group-title="Movies",Some Film
        http://tv.example.com/movie/u/p/2.mp4
        #EXTINF:-1 group-title="Sports",CNN
        http://tv.example.com/live/u/p/3.ts

        """
        let data = Data(text.utf8)
        let chunks = stride(from: 0, to: data.count, by: 16).map { data[$0..<min($0 + 16, data.count)] }
        let recorder = ProgressRecorder()
        let list = try await M3UParser.parse(bytes: HTTPByteStream(chunks: chunks), sourceID: sourceID, expectedBytes: 1234, progress: recorder.callback, progressInterval: .zero)
        let updates = recorder.updates
        #expect(!updates.isEmpty)
        #expect(updates.allSatisfy { $0.bytesExpected == 1234 && $0.kind == .m3u && $0.phase == .downloading })
        #expect(zip(updates, updates.dropFirst()).allSatisfy { $0.channels <= $1.channels && $0.bytesReceived <= $1.bytesReceived })
        #expect(updates.last?.channels == list.channels.count)
        #expect(updates.last?.bytesReceived == Int64(data.count))
    }
}

private extension String {
    /// Portion after the first "/" (the stable key).
    var lastPathComponentish: String { String(split(separator: "/", maxSplits: 1)[1]) }
}
