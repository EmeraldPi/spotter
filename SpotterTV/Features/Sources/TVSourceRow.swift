import IPTVKit
import SpotterModels
import SwiftUI

/// One source as a default-style TV list button. The row's identifier is its position in stored order; the long-press
/// menu lives on the list (`TVSourcesView`), and the same actions are mirrored as accessibility actions here.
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
        Button(action: onEdit) {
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
                    SourceStatusLine(
                        source: source, status: status, isRefreshing: isRefreshing, showsChannelLine: progress == nil)
                }
                Spacer(minLength: 8)
                if isRefreshing && progress == nil {
                    ProgressView()
                        .accessibilityLabel("Refreshing")
                }
            }
            .opacity(source.isEnabled ? 1 : 0.55)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("source-row.\(index)")
        .accessibilityHint("Opens the editor")
        .accessibilityActions {
            if source.isEnabled { Button("Refresh Now", action: onRefresh) }
        }
        .accessibilityAction(named: source.isEnabled ? "Turn Off" : "Turn On", onToggle)
        .accessibilityAction(named: "Delete", onDelete)
    }
}
