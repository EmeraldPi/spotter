import SwiftUI

/// Binds the root "Stream unavailable" alert to the coordinator's refusal state.
enum SourceRefusalPresentation {
    @MainActor static func isPresented(coordinator: PlaybackCoordinator) -> Binding<Bool> {
        Binding(
            get: { coordinator.sourceRefusalMessage != nil },
            set: { presented in
                if !presented { coordinator.acknowledgeSourceRefusal() }
            })
    }
}
