import Foundation
import SpotterModels

public enum M3UParser {
    static let chunkSize = 64 * 1024
    private static let newline = UInt8(ascii: "\n")

    /// Reads `fileURL` in 64 KB chunks and parses it line by line. Invalid UTF-8 never fails the parse.
    public static func parse(fileURL: URL, sourceID: SourceID) throws -> M3UPlaylist {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            throw SourceProblem.storage
        }
        defer { try? handle.close() }

        var state = ParseState(sourceID: sourceID)
        var carry: [UInt8] = []
        var isFirstLine = true

        func handleLine(_ bytes: ArraySlice<UInt8>) {
            var line = bytes
            if isFirstLine {
                isFirstLine = false
                if line.starts(with: [0xEF, 0xBB, 0xBF]) { line = line.dropFirst(3) }
            }
            if line.last == UInt8(ascii: "\r") { line = line.dropLast() }
            state.consume(line)
        }

        while true {
            let chunk: Data
            do {
                chunk = try handle.read(upToCount: chunkSize) ?? Data()
            } catch {
                throw SourceProblem.storage
            }
            if chunk.isEmpty { break }
            carry.append(contentsOf: chunk)
            var start = carry.startIndex
            while let nl = carry[start...].firstIndex(of: newline) {
                handleLine(carry[start..<nl])
                start = nl + 1
            }
            carry.removeSubrange(carry.startIndex..<start)
        }
        if !carry.isEmpty { handleLine(carry[...]) }

        guard state.sawPair else { throw SourceProblem.notAPlaylist }
        return M3UPlaylist(guideURLs: state.guideURLs, channels: state.channels)
    }
}
