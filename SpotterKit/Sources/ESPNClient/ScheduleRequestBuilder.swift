import Foundation

public enum ScheduleRequestBuilder {
    public static func urls(for query: LeagueQuery, now: Date, calendar: Calendar) -> [URL] {
        // Personalized is a fallback: always one range URL with `sport`, never league-scoped, never per day.
        if query.endpoint == .personalized {
            guard query.leagueSlug == nil else { return [] }
            let range = "\(format(now, offset: -1, calendar))-\(format(now, offset: 2, calendar))"
            return [url(for: query, dates: range)].compactMap { $0 }
        }
        let dateStrings: [String]
        switch query.dates {
        case .range:
            dateStrings = ["\(format(now, offset: -1, calendar))-\(format(now, offset: 2, calendar))"]
        case .perDay:
            dateStrings = [format(now, offset: 0, calendar), format(now, offset: 1, calendar)]
        }
        return dateStrings.compactMap { url(for: query, dates: $0) }
    }

    private static func url(for query: LeagueQuery, dates: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        switch query.endpoint {
        case .header:
            components.host = "site.web.api.espn.com"
            components.path = "/apis/v2/scoreboard/header"
            var items = [URLQueryItem(name: "sport", value: query.sport.rawValue)]
            if let league = query.leagueSlug { items.append(URLQueryItem(name: "league", value: league)) }
            items.append(URLQueryItem(name: "dates", value: dates))
            if query.sport == .basketball, let groups = query.groups { items.append(URLQueryItem(name: "groups", value: groups)) }
            items.append(URLQueryItem(name: "limit", value: "500"))
            components.queryItems = items
        case .personalized:
            components.host = "site.api.espn.com"
            components.path = "/apis/personalized/v2/scoreboard/header"
            components.queryItems = [
                URLQueryItem(name: "sport", value: query.sport.rawValue),
                URLQueryItem(name: "dates", value: dates),
                URLQueryItem(name: "limit", value: "500"),
            ]
        case .siteScoreboard:
            guard let league = query.leagueSlug else { return nil }
            components.host = "site.api.espn.com"
            components.path = "/apis/site/v2/sports/\(query.sport.rawValue)/\(league)/scoreboard"
            var items = [URLQueryItem(name: "dates", value: dates)]
            if query.sport == .basketball, let groups = query.groups { items.append(URLQueryItem(name: "groups", value: groups)) }
            items.append(URLQueryItem(name: "limit", value: "500"))
            components.queryItems = items
        }
        return components.url
    }

    private static func format(_ now: Date, offset: Int, _ calendar: Calendar) -> String {
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: calendar.timeZone,
            calendar: Calendar(identifier: .gregorian))
        return day.formatted(style)
    }
}
