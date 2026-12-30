import Foundation
import SpotterModels

/// The short status text of one source row: one line for channels and guide, one for the account, and each distinct
/// problem once (a missing login fails both the channels and the guide with the same message).
struct TVSourceSummary: Equatable {
    let content: String?
    let account: String?
    let problems: [String]

    /// `showsChannels` is false while a progress view reports the channel load in its place.
    init(kind: SourceKind, status: SourceStatus, isRefreshing: Bool, showsChannels: Bool) {
        content = Self.content(status: status, isRefreshing: isRefreshing, showsChannels: showsChannels)
        account = kind == .xtream ? Self.account(status) : nil
        var messages: [String] = []
        for problem in [status.channelsProblem, status.guideProblem].compactMap(\.self)
        where !messages.contains(problem.message) {
            messages.append(problem.message)
        }
        problems = messages
    }

    private static func content(status: SourceStatus, isRefreshing: Bool, showsChannels: Bool) -> String? {
        let channelsMissing = status.channelsRefreshedAt == nil && status.channelsProblem == nil
        let guideMissing = status.guideRefreshedAt == nil && status.guideProblem == nil
        if showsChannels, channelsMissing, isRefreshing { return "Loading channels…" }
        if showsChannels, channelsMissing, guideMissing { return "Not loaded yet" }

        var parts: [String] = []
        if showsChannels {
            if status.channelsRefreshedAt != nil {
                parts.append("\(status.channelCount.formatted()) \(status.channelCount == 1 ? "channel" : "channels")")
            } else if channelsMissing {
                parts.append("Channels: not loaded yet")
            }
        }
        if status.guideRefreshedAt != nil {
            let unit = status.programmeCount == 1 ? "programme" : "programmes"
            parts.append("Guide: \(status.programmeCount.formatted()) \(unit)")
        } else if guideMissing {
            parts.append("Guide: not loaded yet")
        }
        if showsChannels, let refreshed = status.channelsRefreshedAt {
            parts.append("Updated \(refreshed.formatted(.relative(presentation: .named)))")
        }
        return joined(parts)
    }

    private static func account(_ status: SourceStatus) -> String? {
        var parts: [String] = []
        if let expires = status.accountExpiresAt {
            parts.append("Expires \(expires.formatted(.dateTime.month().day().year()))")
        }
        if let connections = status.maxConnections {
            parts.append("Up to \(connections) \(connections == 1 ? "connection" : "connections")")
        }
        return joined(parts)
    }

    private static func joined(_ parts: [String]) -> String? {
        parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
