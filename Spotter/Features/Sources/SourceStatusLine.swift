import SpotterModels
import SwiftUI

/// The secondary lines under a source's name: channels, guide, account, problems.
struct SourceStatusLine: View {
    let source: Source
    let status: SourceStatus
    let isRefreshing: Bool
    /// False while a progress view reports the channel load in its place.
    var showsChannelLine = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !showsChannelLine {
                EmptyView()
            } else if isRefreshing && status.channelsRefreshedAt == nil && status.channelsProblem == nil {
                Text("Loading channels…")
            } else if let refreshed = status.channelsRefreshedAt {
                Text("\(status.channelCount.formatted()) \(status.channelCount == 1 ? "channel" : "channels") · Updated \(refreshed, format: .relative(presentation: .named))")
            } else if status.channelsProblem == nil {
                Text("Channels: not loaded yet")
            }
            if let problem = status.channelsProblem {
                Text(problem.message)
                    .foregroundStyle(.red)
            }

            if status.guideRefreshedAt != nil {
                Text("Guide: \(status.programmeCount.formatted()) \(status.programmeCount == 1 ? "programme" : "programmes")")
            } else if status.guideProblem == nil {
                Text("Guide: not loaded yet")
            }
            if let problem = status.guideProblem {
                Text(problem.message)
                    .foregroundStyle(.red)
            }

            if source.kind == .xtream {
                if let expires = status.accountExpiresAt {
                    Text("Expires \(expires, format: .dateTime.month().day().year())")
                }
                if let connections = status.maxConnections {
                    Text("Up to \(connections) \(connections == 1 ? "connection" : "connections")")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
