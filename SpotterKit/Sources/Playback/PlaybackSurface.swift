import AetherEngine
import SwiftUI

/// Renders a controller's video. It alone branches on whether the controller holds a concrete engine; app views
/// observe controllers only and never receive an engine.
public struct PlaybackSurface: View {
    private let controller: PlaybackController

    public init(controller: PlaybackController) {
        self.controller = controller
    }

    public var body: some View {
        if let engine = controller.surfaceEngine {
            AetherPlayerSurface(engine: engine)
        } else {
            PlaybackSurfacePlaceholder(isDemoPreview: controller.usesPreviewDriver)
        }
    }
}
