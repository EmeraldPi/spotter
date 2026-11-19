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
        var headerChecked = false
        var sawHeader = false

        func handleLine(_ bytes: ArraySlice<UInt8>) {
            var line = bytes
            if isFirstLine {
                isFirstLine = false
                if line.starts(with: [0xEF, 0xBB, 0xBF]) { line = line.dropFirst(3) }
            }
            if line.last == UInt8(ascii: "\r") { line = line.dropLast() }
            if !headerChecked, !line.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) {
                headerChecked = true
                let trimmed = line.drop(while: { $0 == 0x20 || $0 == 0x09 })
                sawHeader = trimmed.count >= 7 && trimmed.prefix(7).elementsEqual("#EXTM3U".utf8.map { $0 }) { ($0 | 0x20) == ($1 | 0x20) || $0 == $1 }
            }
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

        guard state.sawPair || sawHeader else { throw SourceProblem.notAPlaylist }
        return M3UPlaylist(guideURLs: state.guideURLs, channels: state.channels)
    }
}
