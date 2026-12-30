import SwiftUI

/// Everything known about one feed's last check: the main request, then the backup when one ran.
struct ScheduleDiagnosticFeedView: View {
    let feed: ScheduleDiagnosticFeed

    var body: some View {
        List {
            ForEach(feed.parts, id: \.self) { part in
                Section(part.title) {
                    ForEach(part.facts, id: \.self) { fact in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.label).font(.subheadline).foregroundStyle(.secondary)
                            Text(fact.value)
                        }
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .navigationTitle(feed.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
