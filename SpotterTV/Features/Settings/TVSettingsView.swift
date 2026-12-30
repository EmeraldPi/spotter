import CloudSync
import SpotterModels
import SwiftUI

/// The Settings tab on tvOS, laid out like the system Settings app: `TVSettingsScreen` keeps the symbol pane fixed on the left
/// while a navigation stack in the right column holds the nine rows and every screen they open. Focus only highlights; a click
/// opens. Back returns focus to the row.
struct TVSettingsView: View {
    /// Forwarded to the List details: first-row focus scrolls their list fully to the top.
    private let tabBarFade: TVTabBarFadeController?
    /// A change pops to the main list (see `TVSettingsReturnPolicy`).
    private let resetCount: Int
    @Environment(PreferencesStore.self) private var preferencesStore
    @Environment(SyncCoordinator.self) private var syncCoordinator
    @State private var path: [TVSettingsDetail]
    /// One model for the root's On/Off summary and the iCloud screen, so a demo flip shows on both.
    @State private var syncModel = TVSyncSectionModel(demo: TVSettingsView.demoSync)
    @FocusState private var focusedItem: TVSettingsItem?
    @State private var highlighted: TVSettingsItem

    #if DEBUG
    /// `initialPath` is demo only: starts with routes already pushed. Absent in Release builds.
    init(initialPath: [SettingsRoute] = [], tabBarFade: TVTabBarFadeController? = nil, resetCount: Int = 0) {
        self.tabBarFade = tabBarFade
        self.resetCount = resetCount
        _path = State(initialValue: initialPath.map(TVSettingsDetail.shared))
        _highlighted = State(initialValue: initialPath.first.map { TVSettingsDetail.shared($0).item } ?? .favorites)
    }
    #else
    init(tabBarFade: TVTabBarFadeController? = nil, resetCount: Int = 0) {
        self.tabBarFade = tabBarFade
        self.resetCount = resetCount
        _path = State(initialValue: [])
        _highlighted = State(initialValue: .favorites)
    }
    #endif

    private static var demoSync: SyncSettingsSnapshot? {
        #if DEBUG
        SyncDemoArgument.value.map(SyncPreviewData.snapshot(for:))
        #else
        nil
        #endif
    }

    var body: some View {
        TVSettingsScreen(symbol: (path.first?.item ?? highlighted).symbol, detailTitle: path.last?.title) {
            NavigationStack(path: $path) {
                rootRows
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: TVSettingsDetail.self) { detail in
                        // Pushed details only (never the root): Menu pops back toward the root list
                        // with same-row focus restoration; empty details take focus (see shell).
                        TVSettingsDetailShell {
                            if !path.isEmpty { path.removeLast() }
                        } content: {
                            screen(for: detail)
                        }
                        .toolbar(.hidden, for: .navigationBar)
                    }
            }
        }
        .onChange(of: resetCount) {
            guard !path.isEmpty else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { path = [] }
        }
    }

    private var rootRows: some View {
        TVSettingsColumn {
            ForEach(TVSettingsItem.allCases, id: \.self) { item in
                Button {
                    path.append(item.detail)
                } label: {
                    TVSettingsRowLabel(title: item.title, value: summary(for: item), mark: .chevron)
                }
                .buttonStyle(TVSettingsRowStyle())
                .focused($focusedItem, equals: item)
                .accessibilityLabel(item.title)
                .accessibilityValue(summary(for: item) ?? "")
            }
            if let problem = preferencesStore.saveProblem {
                Text(problem)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .focusable()
            }
        }
        .defaultFocus($focusedItem, highlighted)
        .onChange(of: focusedItem) { _, item in
            // Leaving the rows (the tab bar) keeps the last symbol; equal writes are skipped (Observation notifies anyway).
            if let item, item != highlighted { highlighted = item }
            // Focus on the first row completes the scroll to the very top (see controller).
            if item == .favorites { tabBarFade?.scrollToTop() }
        }
    }

    @ViewBuilder private func screen(for detail: TVSettingsDetail) -> some View {
        switch detail {
        case .appearance: TVSettingsColumn { TVAppearanceSection() }
        case .sourceRefresh: TVSettingsColumn { TVRefreshIntervalsSection() }
        case .iCloud: TVSettingsColumn { TVSyncSection(model: syncModel) }
        case .components: TVComponentsView(tabBarFade: tabBarFade)
        case .credits: TVCreditsView(tabBarFade: tabBarFade)
        case .shared(.favorites): TVFavoritesSettingsView(tabBarFade: tabBarFade)
        case .shared(.hiddenLeagues): TVHiddenLeaguesSettingsView(tabBarFade: tabBarFade)
        case .shared(.leagueOrder): TVLeagueOrderSettingsView(tabBarFade: tabBarFade)
        case .shared(.about): TVAboutView(tabBarFade: tabBarFade)
        case .shared(.diagnostics): TVScheduleDiagnosticsView().modifier(TVSettingsListMargins())
        case .shared(.syncDiagnostics): TVSyncDiagnosticsView().modifier(TVSettingsListMargins())
        case .shared(.disclosure(let id)): TVDisclosureRouteView(id: id, tabBarFade: tabBarFade)
        case .shared(.license(let resource)): TVLicenseTextView(resource: resource, tabBarFade: tabBarFade)
        }
    }

    /// The live trailing summary of a row: the appearance choice and the sync state; nil for the other rows.
    private func summary(for item: TVSettingsItem) -> String? {
        switch item {
        case .appearance: TVAppearanceSection.title(for: preferencesStore.preferences.appearance)
        case .iCloud: SyncStatusPresentation.toggleValue(isOn: syncModel.state(live: syncCoordinator).isEnabled)
        default: nil
        }
    }
}

/// Shell around every pushed Settings detail (never the root): Menu pops one level back toward the root list (whose
/// `.defaultFocus` restores the same row) instead of exiting the app. Every detail must render something focusable in every
/// state, empty and loading included, or Menu has no focused view to route through. The shell never takes focus itself: a
/// focusable container keeps focus from the rows inside it.
private struct TVSettingsDetailShell<Content: View>: View {
    let onExit: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        content().onExitCommand { onExit() }
    }
}

/// Keeps the List based screens' focused rows inside the column's clip, as `TVSettingsColumn` does for the capsules.
private struct TVSettingsListMargins: ViewModifier {
    @Environment(\.tvSettingsBleed) private var bleed

    func body(content: Content) -> some View {
        content.contentMargins(.all, bleed, for: .scrollContent)
    }
}
