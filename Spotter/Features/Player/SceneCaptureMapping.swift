import UIKit

/// Reads the scene's capture state as "mirrored". A screen recording also reads as captured and cannot be told
/// apart from a mirror, so a recording hides the stays-local notice too (a documented limitation).
enum SceneCaptureMapping {
    static func isMirrored(_ state: UISceneCaptureState) -> Bool {
        switch state {
        case .active: true
        case .inactive, .unspecified: false
        @unknown default: false
        }
    }
}
