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

    @Test func isGzipDetectsMagic() throws {
        #expect(try GzipInflater.isGzip(fileURL: fixture("xmltv-basic", "xml.gz")))
        #expect(try !GzipInflater.isGzip(fileURL: fixture("xmltv-basic", "xml")))
        let dir = try scratchDirectory()
        let empty = dir.appending(path: "empty")
        try Data().write(to: empty)
        #expect(try !GzipInflater.isGzip(fileURL: empty))
    }
}
