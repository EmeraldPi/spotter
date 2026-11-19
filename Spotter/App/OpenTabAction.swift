import SwiftUI

struct OpenTabAction {
    let open: @MainActor (AppTab) -> Void

    @MainActor
    func callAsFunction(_ tab: AppTab) {
        open(tab)
    }
}

extension EnvironmentValues {
    @Entry var openTab = OpenTabAction { _ in }
}
