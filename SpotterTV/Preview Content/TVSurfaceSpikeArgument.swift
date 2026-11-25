#if DEBUG
import Foundation

/// `-SpotterSurfaceSpike <url>`: DEBUG-only real-engine loopback harness. No demo flag needed.
/// Only ONE credential-free loopback fixture is accepted (review A1), so an accidental environment value, a
/// foreign host, userinfo or a token can never reach launch arguments, logs or a network request.
///
/// `-SpotterSurfaceSpikeTiles 4` (Phase 7 Task 9) asks for four engine instances on that one fixture. It accepts exactly
/// "4"; absent means one surface. Any other value, a missing value, or the flag without the URL flag keeps the spike inert.
enum TVSurfaceSpikeArgument {
    static let flag = "-SpotterSurfaceSpike"
    static let tilesFlag = "-SpotterSurfaceSpikeTiles"
    static let fixtureText = "http://127.0.0.1:8765/live.m3u8"

    struct Value: Equatable {
        let url: URL
        /// 1 (the single-surface spike) or 4 (four engine instances).
        let tiles: Int
    }

    static var value: Value? { parse(ProcessInfo.processInfo.arguments) }
    static var requested: Bool { isRequested(ProcessInfo.processInfo.arguments) }

    /// Either spike flag is present at all, valid or not. A rejected value, or an orphan tile-count flag, must stay inert and
    /// never fall through to live startup.
    static func isRequested(_ args: [String]) -> Bool { args.contains(flag) || args.contains(tilesFlag) }

    /// True only for the exact fixture string, byte for byte.
    static func isFixture(_ text: String) -> Bool { text == fixtureText }

    static func parse(_ args: [String]) -> Value? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        let text = args[index + 1]
        guard isFixture(text), let url = URL(string: text) else { return nil }
        var tiles = 1
        if let tilesIndex = args.firstIndex(of: tilesFlag) {
            guard args.indices.contains(tilesIndex + 1), args[tilesIndex + 1] == "4" else { return nil }
            tiles = 4
        }
        return Value(url: url, tiles: tiles)
    }
}
#endif
