import Foundation

/// What the system's Picture in Picture controller reports. Delivered on the main actor.
enum PlayerPiPSystemEvent {
    case possibleChanged(Bool)
    case willStart
    case didStart
    case didStop
    case failedToStart
    /// The user tapped the window's restore button; the completion tells the system the UI is back.
    case restoreUI(completion: @MainActor (Bool) -> Void)
}

/// The thin seam over one AVKit Picture in Picture controller, so the binding logic is tested with a fake.
@MainActor
protocol PlayerPiPSystemControlling: AnyObject {
    var isPictureInPicturePossible: Bool { get }
    var isPictureInPictureActive: Bool { get }
    func start()
    func stop()
    /// Drops every observation and delegate; nothing from this controller is delivered afterwards.
    func invalidate()
    var events: (@MainActor (PlayerPiPSystemEvent) -> Void)? { get set }
}
