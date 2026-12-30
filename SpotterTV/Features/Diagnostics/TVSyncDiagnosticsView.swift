import SwiftUI

/// Sync diagnostics on tvOS: the phone's sections, rows and copy as Settings rows, each a highlighted focus stop.
/// Reads the injected coordinator only; starts no pass, fetch or write.
///
/// OWNER COPY REVIEW: copy comes from `SyncDiagnosticsPresentation`.
struct TVSyncDiagnosticsView: View {
    var tabBarFade: TVTabBarFadeController?
    @Environment(SyncCoordinator.self) private var coordinator
    @Environment(\.tvSettingsRowHeight) private var height
    @State private var snapshot: SyncDiagnosticsSnapshot?
    @FocusState private var topRowFocused: Bool

    var body: some View {
        TVSettingsColumn {
            if let snapshot {
                let sections = SyncDiagnosticsPresentation.sections(for: snapshot, locale: .current, timeZone: .current)
                // Positions, not the sections' random ids: a refreshed snapshot must not drop focus.
                ForEach(sections.indices, id: \.self) { section in
                    Text(sections[section].title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, height * 0.45)
                        .padding(.top, section == 0 ? 0 : height * 0.3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(sections[section].rows.indices, id: \.self) { row in
                        let isTop = section == 0 && row == 0
                        let item = sections[section].rows[row]
                        if isTop {
                            TVSettingsInfoRow(title: item.title, detail: item.detail)
                                .modifier(TVSettingsTopRow(tabBarFade: tabBarFade))
                                .focused($topRowFocused)
                                // The focused loading note is gone: claim the first row.
                                .onAppear { topRowFocused = true }
                        } else {
                            TVSettingsInfoRow(title: item.title, detail: item.detail)
                        }
                    }
                    if let footer = sections[section].footer { TVSettingsNote(text: footer) }
                }
            } else {
                TVSettingsNote(text: "Loading…")
            }
        }
        .task(id: coordinator.availability) {
            snapshot = await coordinator.diagnosticsSnapshot()
        }
    }
}
