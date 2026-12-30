import IPTVKit
import SpotterModels
import SwiftUI

/// One source as a TV list row. A click opens a menu with every action, so none is hidden behind a long press; the same
/// actions are mirrored as accessibility actions. The row's identifier is its position in stored order.
struct TVSourceRow: View {
    let source: Source
    let status: SourceStatus
    let isRefreshing: Bool
    var progress: LoadProgress?
    var previousCount: Int?
    let index: Int
    let onEdit: () -> Void
    let onRefresh: () -> Void
    let onToggle: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let summary = TVSourceSummary(
            kind: source.kind, status: status, isRefreshing: isRefreshing, showsChannels: progress == nil)
        Menu {
            if source.isEnabled {
                Button("Refresh Now", systemImage: "arrow.clockwise", action: onRefresh)
            }
            Button(
                source.isEnabled ? "Turn Off" : "Turn On",
                systemImage: source.isEnabled ? "pause.circle" : "play.circle", action: onToggle)
            Button("Edit", systemImage: "pencil", action: onEdit)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        } label: {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(source.name)
                            .font(.headline)
                        Text(source.kind == .m3u ? "M3U" : "Xtream")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background(.fill.tertiary, in: .capsule)
                        if !source.isEnabled {
                            Text("Off")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let progress {
                        LoadProgressView(progress: progress, previousCount: previousCount)
                    }
                    Group {
                        ForEach(summary.problems, id: \.self) { problem in
                            TVSourceProblemText(message: problem)
                        }
                        if let content = summary.content { Text(content) }
                        if let account = summary.account { Text(account) }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if isRefreshing && progress == nil {
                    ProgressView()
                        .accessibilityLabel("Refreshing")
                }
            }
            .opacity(source.isEnabled ? 1 : 0.55)
        }
        .menuStyle(.button)
        .buttonStyle(TVSourceRowStyle())
        .accessibilityIdentifier("source-row.\(index)")
        .accessibilityHint("Opens the actions for this source")
        .accessibilityActions {
            if source.isEnabled { Button("Refresh Now", action: onRefresh) }
        }
        .accessibilityAction(named: "Edit", onEdit)
        .accessibilityAction(named: source.isEnabled ? "Turn Off" : "Turn On", onToggle)
        .accessibilityAction(named: "Delete", onDelete)
    }
}
