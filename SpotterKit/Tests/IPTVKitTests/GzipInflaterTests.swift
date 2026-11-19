import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct GzipInflaterTests {
    func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    func scratchDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func inflateMatchesPlainFixture() throws {
        let out = try scratchDirectory().appending(path: "out.xml")
        try GzipInflater.inflate(fileURL: fixture("xmltv-basic", "xml.gz"), to: out)
        #expect(try Data(contentsOf: out) == Data(contentsOf: fixture("xmltv-basic", "xml")))
    }

    @Test func inflateRejectsCorruptTrailer() throws {
        var bytes = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        bytes[bytes.count - 8] ^= 0xFF   // first CRC32 byte
        let dir = try scratchDirectory()
        let input = dir.appending(path: "bad.gz")
        try bytes.write(to: input)
        #expect(throws: SourceProblem.guideUnreadable) {
            try GzipInflater.inflate(fileURL: input, to: dir.appending(path: "out.xml"))
        }
    }

    @Test func inflateRejectsGarbage() throws {
        let dir = try scratchDirectory()
        let input = dir.appending(path: "junk.gz")
        try Data([0x1F, 0x8B, 0x08, 0x00, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]).write(to: input)
        #expect(throws: SourceProblem.guideUnreadable) {
            try GzipInflater.inflate(fileURL: input, to: dir.appending(path: "out.xml"))
        }
    }

    @Test func inflateConcatenatedMembers() throws {
        let gz = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        let dir = try scratchDirectory()
        let input = dir.appending(path: "double.gz")
        try (gz + gz).write(to: input)
        let out = dir.appending(path: "out.xml")
        try GzipInflater.inflate(fileURL: input, to: out)
        let plain = try Data(contentsOf: fixture("xmltv-basic", "xml"))
        #expect(try Data(contentsOf: out) == plain + plain)
    }

    @Test func trailingZeroPaddingIgnored() throws {
        let gz = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        let dir = try scratchDirectory()
        let input = dir.appending(path: "padded.gz")
        try (gz + Data(count: 512)).write(to: input)
        let out = dir.appending(path: "out.xml")
        try GzipInflater.inflate(fileURL: input, to: out)
        #expect(try Data(contentsOf: out) == Data(contentsOf: fixture("xmltv-basic", "xml")))
    }

    @Test func trailingGarbageIgnored() throws {
        let gz = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        let dir = try scratchDirectory()
        let input = dir.appending(path: "garbage.gz")
        try (gz + Data("garbage".utf8)).write(to: input)
        let out = dir.appending(path: "out.xml")
        try GzipInflater.inflate(fileURL: input, to: out)
        #expect(try Data(contentsOf: out) == Data(contentsOf: fixture("xmltv-basic", "xml")))
    }

    @Test func truncatedMemberThrows() throws {
        let gz = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        let dir = try scratchDirectory()
        let input = dir.appending(path: "cut.gz")
        try gz.dropLast(20).write(to: input)
        #expect(throws: SourceProblem.guideUnreadable) {
            try GzipInflater.inflate(fileURL: input, to: dir.appending(path: "out.xml"))
        }
    }

    @Test func secondMemberMagicStraddlesChunkBoundary() throws {
        let gz = try Data(contentsOf: fixture("xmltv-basic", "xml.gz"))
        // Pad the first member's header with an FEXTRA field so it is exactly chunkSize - 1 bytes long.
        let pad = GzipInflater.chunkSize - 1 - gz.count - 2
        #expect(pad > 0 && pad < 65_536)
        var first = Data(gz[0..<10])
        first[3] |= 0x04
        first.append(contentsOf: [UInt8(pad & 0xFF), UInt8(pad >> 8)])
        first.append(Data(count: pad))
        first.append(gz[10...])
        #expect(first.count == GzipInflater.chunkSize - 1)
        let combined = first + gz
        #expect(combined[GzipInflater.chunkSize - 1] == 0x1F)
        #expect(combined[GzipInflater.chunkSize] == 0x8B)
        let dir = try scratchDirectory()
        let input = dir.appending(path: "straddle.gz")
        try combined.write(to: input)
        let out = dir.appending(path: "out.xml")
        try GzipInflater.inflate(fileURL: input, to: out)
        let plain = try Data(contentsOf: fixture("xmltv-basic", "xml"))
        #expect(try Data(contentsOf: out) == plain + plain)
    }

    @Test func isGzipDetectsMagic() throws {
        #expect(try GzipInflater.isGzip(fileURL: fixture("xmltv-basic", "xml.gz")))
        #expect(try !GzipInflater.isGzip(fileURL: fixture("xmltv-basic", "xml")))
        let dir = try scratchDirectory()
        let empty = dir.appending(path: "empty")
        try Data().write(to: empty)
        #expect(try !GzipInflater.isGzip(fileURL: empty))
    }
}
