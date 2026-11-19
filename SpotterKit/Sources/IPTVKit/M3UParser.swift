import Foundation
import SpotterModels

public enum M3UParser {
    private static let chunkSize = 64 * 1024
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

private struct Attributes {
    var tvgID: String?
    var tvgName: String?
    var logo: String?
    var group: String?
    var chno: String?
    var guideLists: [String] = []
    var displayName = ""
}

private struct ParseState {
    let sourceID: SourceID
    var guideURLs: [URL] = []
    var channels: [Channel] = []
    var sawPair = false
    private var pending: Attributes?
    private var pendingExtGroup: String?
    private var keyCounts: [String: Int] = [:]

    init(sourceID: SourceID) {
        self.sourceID = sourceID
    }

    mutating func consume(_ line: ArraySlice<UInt8>) {
        guard let first = line.first(where: { $0 != 0x20 && $0 != 0x09 }) else { return }
        if first == UInt8(ascii: "#") {
            let text = line.drop { $0 == 0x20 || $0 == 0x09 }
            if hasPrefix(text, "#EXTINF:") {
                pending = Self.parseAttributes(text.dropFirst(8), skipDuration: true)
                pendingExtGroup = nil
            } else if hasPrefix(text, "#EXTM3U") {
                let header = Self.parseAttributes(text.dropFirst(7), skipDuration: false)
                for list in header.guideLists {
                    for piece in list.split(separator: ",") {
                        let trimmed = piece.trimmingCharacters(in: .whitespaces)
                        if let url = Self.httpURL(trimmed) { guideURLs.append(url) }
                    }
                }
            } else if hasPrefix(text, "#EXTGRP:"), pending != nil {
                let g = String(decoding: text.dropFirst(8), as: UTF8.self).trimmingCharacters(in: .whitespaces)
                pendingExtGroup = g.isEmpty ? nil : g
            }
            return
        }
        guard let attrs = pending else { return }
        pending = nil
        let group = pendingExtGroup
        pendingExtGroup = nil
        let urlText = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard let url = Self.httpURL(urlText) else { return }
        sawPair = true
        let name = attrs.displayName.trimmingCharacters(in: .whitespaces)
        let finalGroup = attrs.group ?? group
        if VODFilter.isVOD(url: url, group: finalGroup) || SectionHeaderFilter.isSectionHeader(name) { return }
        let tvgID = attrs.tvgID
        var key = "\(tvgID ?? "")|\(Self.slug(name))"
        let count = (keyCounts[key] ?? 0) + 1
        keyCounts[key] = count
        if count > 1 { key += "#\(count)" }
        channels.append(Channel(
            id: ChannelID(sourceID: sourceID, key: key),
            sourceID: sourceID,
            name: name,
            normalizedName: ChannelNameNormalizer.normalize(name),
            tvgID: tvgID,
            tvgName: attrs.tvgName,
            logoURL: attrs.logo.flatMap { URL(string: $0) },
            group: finalGroup,
            number: attrs.chno.flatMap { Int($0) },
            quality: ChannelNameNormalizer.quality(of: name),
            isBackup: ChannelNameNormalizer.isBackup(name),
            streamURL: url
        ))
    }

    private func hasPrefix(_ bytes: ArraySlice<UInt8>, _ prefix: StaticString) -> Bool {
        let p = UnsafeBufferPointer(start: prefix.utf8Start, count: prefix.utf8CodeUnitCount)
        guard bytes.count >= p.count else { return false }
        var i = bytes.startIndex
        for b in p {
            if lower(bytes[i]) != lower(b) { return false }
            i += 1
        }
        return true
    }

    private func lower(_ b: UInt8) -> UInt8 { b >= 65 && b <= 90 ? b + 32 : b }

    private static func httpURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// Lowercased, runs of non-alphanumerics collapsed to a single `-`, edges trimmed.
    private static func slug(_ name: String) -> String {
        var out = String.UnicodeScalarView()
        var pendingDash = false
        for s in name.lowercased().unicodeScalars {
            let word = s.isASCII
                ? ((s.value >= 97 && s.value <= 122) || (s.value >= 48 && s.value <= 57))
                : (s.properties.isAlphabetic || s.properties.numericType != nil)
            if word {
                if pendingDash && !out.isEmpty { out.append("-") }
                pendingDash = false
                out.append(s)
            } else {
                pendingDash = true
            }
        }
        return String(out)
    }

    /// Scans `key=value` pairs, then (for EXTINF) the display name after the first comma outside quotes.
    private static func parseAttributes(_ bytes: ArraySlice<UInt8>, skipDuration: Bool) -> Attributes {
        var result = Attributes()
        var i = bytes.startIndex
        let end = bytes.endIndex
        func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 }
        if skipDuration {
            while i < end, !isSpace(bytes[i]), bytes[i] != UInt8(ascii: ",") { i += 1 }
        }
        while i < end {
            while i < end, isSpace(bytes[i]) { i += 1 }
            guard i < end else { break }
            if bytes[i] == UInt8(ascii: ",") {
                if skipDuration { result.displayName = String(decoding: bytes[(i + 1)...], as: UTF8.self) }
                return result
            }
            let keyStart = i
            while i < end, bytes[i] != UInt8(ascii: "="), !isSpace(bytes[i]), bytes[i] != UInt8(ascii: ",") { i += 1 }
            let key = bytes[keyStart..<i]
            guard i < end, bytes[i] == UInt8(ascii: "=") else { continue }
            i += 1
            var value: ArraySlice<UInt8>
            if i < end, bytes[i] == UInt8(ascii: "\"") || bytes[i] == UInt8(ascii: "'") {
                let quote = bytes[i]
                i += 1
                let vStart = i
                while i < end, bytes[i] != quote { i += 1 }
                value = bytes[vStart..<i]
                if i < end { i += 1 }
            } else {
                let vStart = i
                while i < end, !isSpace(bytes[i]), bytes[i] != UInt8(ascii: ",") { i += 1 }
                value = bytes[vStart..<i]
            }
            guard !value.isEmpty else { continue }
            assign(key: key, value: value, to: &result)
        }
        return result
    }

    private static func assign(key: ArraySlice<UInt8>, value: ArraySlice<UInt8>, to result: inout Attributes) {
        func keyIs(_ name: StaticString) -> Bool {
            guard key.count == name.utf8CodeUnitCount else { return false }
            var i = key.startIndex
            for k in UnsafeBufferPointer(start: name.utf8Start, count: name.utf8CodeUnitCount) {
                let b = key[i]
                if (b >= 65 && b <= 90 ? b + 32 : b) != k { return false }
                i += 1
            }
            return true
        }
        let text = { String(decoding: value, as: UTF8.self) }
        if keyIs("tvg-id") { result.tvgID = text() }
        else if keyIs("tvg-name") { result.tvgName = text() }
        else if keyIs("tvg-logo") { result.logo = text() }
        else if keyIs("group-title") { result.group = text() }
        else if keyIs("tvg-chno") { result.chno = text() }
        else if keyIs("x-tvg-url") || keyIs("url-tvg") || keyIs("tvg-url") { result.guideLists.append(text()) }
    }
}
