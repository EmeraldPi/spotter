import Foundation
import SpotterModels

/// A display-safe description of one ESPN request. Built only from validated sport/league/dates fields; there is no
/// raw-URL property, and every other URL component (credentials, tokens, groups, limit, ...) is dropped.
public struct ScheduleRequestLabel: Sendable, Equatable {
    /// Shown instead of a label when the address was rejected.
    public static let unavailableText = "Request details unavailable."

    public let text: String

    /// Returns nil unless `url` is exactly an ESPN address that matches `query` (HTTPS, exact host and path, no
    /// userinfo/port, one valid value for each allowed field).
    public init?(url: URL, query: LeagueQuery) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil, components.port == nil,
              let host = components.host?.lowercased()
        else { return nil }
        if let slug = query.leagueSlug, !Self.isValidSlug(slug) { return nil }
        let items = components.queryItems ?? []
        let path = components.percentEncodedPath

        let canonical: String
        switch query.endpoint {
        case .header:
            guard host == "site.web.api.espn.com", path == "/apis/v2/scoreboard/header",
                  let sport = Self.single("sport", in: items), sport == query.sport.rawValue,
                  let dates = Self.single("dates", in: items), Self.isValidDates(dates)
            else { return nil }
            let leagueItems = items.filter { $0.name == "league" }
            var text = "site.web.api.espn.com/apis/v2/scoreboard/header?sport=\(sport)"
            switch (query.leagueSlug, leagueItems.count) {
            case (nil, 0): break
            case (let slug?, 1) where leagueItems[0].value == slug: text += "&league=\(slug)"
            default: return nil
            }
            canonical = text + "&dates=\(dates)"
        case .personalized:
            guard host == "site.api.espn.com", path == "/apis/personalized/v2/scoreboard/header",
                  query.leagueSlug == nil, !items.contains(where: { $0.name == "league" }),
                  let sport = Self.single("sport", in: items), sport == query.sport.rawValue,
                  let dates = Self.single("dates", in: items), Self.isValidDates(dates),
                  let limit = Self.single("limit", in: items), (1...3).contains(limit.unicodeScalars.count),
                  Self.isDigits(limit, count: limit.unicodeScalars.count)
            else { return nil }
            canonical =
                "site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=\(sport)&dates=\(dates)&limit=\(limit)"
        case .siteScoreboard:
            guard host == "site.api.espn.com", let slug = query.leagueSlug,
                  path == "/apis/site/v2/sports/\(query.sport.rawValue)/\(slug)/scoreboard",
                  let dates = Self.single("dates", in: items), Self.isValidDates(dates)
            else { return nil }
            canonical = "site.api.espn.com/apis/site/v2/sports/\(query.sport.rawValue)/\(slug)/scoreboard?dates=\(dates)"
        }
        self.text = canonical
    }

    private static func single(_ name: String, in items: [URLQueryItem]) -> String? {
        let matches = items.filter { $0.name == name }
        guard matches.count == 1 else { return nil }
        return matches[0].value
    }

    private static func isDigits(_ string: some StringProtocol, count: Int) -> Bool {
        string.unicodeScalars.count == count && string.unicodeScalars.allSatisfy { $0.value >= 0x30 && $0.value <= 0x39 }
    }

    private static func isValidDates(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        return (parts.count == 1 || parts.count == 2) && parts.allSatisfy { isDigits($0, count: 8) }
    }

    private static func isValidSlug(_ slug: String) -> Bool {
        guard !slug.isEmpty, slug != ".", slug != "..", !slug.contains("..") else { return false }
        return slug.unicodeScalars.allSatisfy {
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A)
                || ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "." || $0 == "_" || $0 == "-"
        }
    }
}
