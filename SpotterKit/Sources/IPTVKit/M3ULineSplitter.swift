import Foundation
import SpotterModels

/// Splits incoming byte chunks into lines and feeds them to `ParseState`. Chunk boundaries may fall anywhere.
struct M3ULineSplitter {
    private static let newline = UInt8(ascii: "\n")
    private var state: ParseState
    private var carry: [UInt8] = []
    private var isFirstLine = true
    private var headerChecked = false
    private var sawHeader = false

    /// Channels kept so far (after VOD and section-header filtering).
    var channelCount: Int { state.channels.count }

    init(sourceID: SourceID) {
        state = ParseState(sourceID: sourceID)
    }

    mutating func feed(_ chunk: some Sequence<UInt8>) {
        carry.append(contentsOf: chunk)
        var start = carry.startIndex
        while let nl = carry[start...].firstIndex(of: Self.newline) {
            handleLine(carry[start..<nl])
            start = nl + 1
        }
        carry.removeSubrange(carry.startIndex..<start)
    }

    mutating func finish() throws -> M3UPlaylist {
        if !carry.isEmpty {
            let rest = carry
            carry = []
            handleLine(rest[...])
        }
        guard state.sawPair || sawHeader else { throw SourceProblem.notAPlaylist }
        return M3UPlaylist(guideURLs: state.guideURLs, channels: state.channels)
    }

    private mutating func handleLine(_ bytes: ArraySlice<UInt8>) {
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
}
