import IPTVKit
import SpotterModels
import SwiftUI

struct SourceRow: View {
    let source: Source
    let status: SourceStatus
    let isRefreshing: Bool
    var progress: LoadProgress?
    var previousCount: Int?
    let onEdit: () -> Void
    let onRefresh: () -> Void
    let onToggle: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onEdit) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(source.name)
                            .font(.headline)
                        Text(source.kind == .m3u ? "M3U" : "Xtream")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.fill.tertiary, in: .capsule)
                        if !source.isEnabled {
                            Text("Off")
                                .font(.caption2.weight(.semibold))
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
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the editor")
        .accessibilityActions {
            if source.isEnabled { Button("Refresh Now", action: onRefresh) }
        }
        .accessibilityAction(named: source.isEnabled ? "Turn Off" : "Turn On", onToggle)
        .accessibilityAction(named: "Delete", onDelete)
    }
}
