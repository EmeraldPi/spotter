import Foundation

public struct NetworkAliasTable: Sendable {
    public static let standard: NetworkAliasTable = {
        guard let url = Bundle.module.url(forResource: "network-aliases", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let aliases = try? JSONDecoder().decode([NetworkAlias].self, from: data)
        else { fatalError("network-aliases.json is missing or invalid") }
        return NetworkAliasTable(aliases: aliases)
    }()

    static let feedTokens = ["east", "west", "pacific", "feed"]

    public let aliases: [NetworkAlias]
    private let byESPNName: [String: NetworkAlias]
    private let prefixes: [(prefix: String, alias: NetworkAlias)]
    private let channelKeysByAlias: [String: [String]]
    private let allChannelNames: Set<String>

    public init(aliases: [NetworkAlias]) {
        self.aliases = aliases
        var byName: [String: NetworkAlias] = [:]
        var prefixes: [(prefix: String, alias: NetworkAlias)] = []
        var channelKeys: [String: [String]] = [:]
        var allNames: Set<String> = []
        for alias in aliases {
            for name in alias.espnNames {
                let normalized = NetworkNormalizer.normalize(name)
                if !normalized.isEmpty, byName[normalized] == nil { byName[normalized] = alias }
            }
            for prefix in alias.espnPrefixes ?? [] {
                prefixes.append((NetworkNormalizer.normalize(prefix), alias))
            }
            let keys = alias.channelNames.map(NetworkNormalizer.normalize).filter { !$0.isEmpty }
            channelKeys[alias.key] = keys
            allNames.formUnion(keys)
        }
        self.byESPNName = byName
        self.prefixes = prefixes
        self.channelKeysByAlias = channelKeys
        self.allChannelNames = allNames
    }

    public func alias(forESPNName normalized: String) -> NetworkAlias? {
        if let alias = byESPNName[normalized] { return alias }
        for entry in prefixes where normalized.hasPrefix(entry.prefix + " ") { return entry.alias }
        return nil
    }

    /// The alias's normalized channel names.
    func channelKeys(for alias: NetworkAlias) -> [String] {
        channelKeysByAlias[alias.key] ?? []
    }

    /// True when a normalized channel name equals ANY alias channel name, optionally followed by one feed token.
    func isAliasChannelName(_ normalized: String) -> Bool {
        if allChannelNames.contains(normalized) { return true }
        guard let space = normalized.lastIndex(of: " ") else { return false }
        let feed = normalized[normalized.index(after: space)...]
        return Self.feedTokens.contains(String(feed)) && allChannelNames.contains(String(normalized[..<space]))
    }
}
