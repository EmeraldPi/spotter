#if DEBUG
import Foundation

/// `-SpotterSurfaceSpike <url>`: DEBUG-only real-engine loopback harness. No demo flag needed.
/// Only ONE credential-free loopback fixture is accepted (review A1), so an accidental environment value, a
/// foreign host, userinfo or a token can never reach launch arguments, logs or a network request.
enum TVSurfaceSpikeArgument {
    static let flag = "-SpotterSurfaceSpike"
    static let fixtureText = "http://127.0.0.1:8765/live.m3u8"

    struct Value: Equatable { let url: URL }

    static var value: Value? { parse(ProcessInfo.processInfo.arguments) }
    static var requested: Bool { isRequested(ProcessInfo.processInfo.arguments) }

    /// The flag is present at all, valid or not. A rejected value must stay inert, never fall through to live startup.
    static func isRequested(_ args: [String]) -> Bool { args.contains(flag) }

    /// True only for the exact fixture string, byte for byte.
    static func isFixture(_ text: String) -> Bool { text == fixtureText }

    static func parse(_ args: [String]) -> Value? {
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        let text = args[index + 1]
        guard isFixture(text), let url = URL(string: text) else { return nil }
        return Value(url: url)
    }
}
#endif
