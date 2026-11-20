import SwiftUI

struct OpenSearchAction {
    let open: @MainActor (String) -> Void

    @MainActor
    func callAsFunction(_ query: String) {
        open(query)
    }
}

extension EnvironmentValues {
    @Entry var openSearch = OpenSearchAction { _ in }
}
