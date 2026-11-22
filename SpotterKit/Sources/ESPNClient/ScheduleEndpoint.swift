public enum ScheduleEndpoint: Sendable, Hashable {
    /// `site.web.api.espn.com/apis/v2/scoreboard/header`
    case header
    /// `site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard`
    case siteScoreboard
    /// `site.api.espn.com/apis/personalized/v2/scoreboard/header` (fallback only; always with sport)
    case personalized
}
