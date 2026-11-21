import Foundation
import Observation

/// The single owner of the Search tab's query and detail path. The root creates one and shares it with the tab and
/// the `openSearch` action; nothing keeps a second view-local copy, so tab changes and view recreation never lose a
/// typed or prefilled query. Only an explicit `open` replaces what the user typed.
@MainActor
@Observable
final class SearchNavigationState {
    var query = ""
    var path: [SearchRoute] = []
    /// Changes on every `open`, even for identical text, so views can react to a repeated prefill.
    private(set) var requestID = UUID()

    /// Replaces the query, clears any pushed detail and starts a new request.
    func open(_ query: String) {
        self.query = query
        path = []
        requestID = UUID()
    }
}
