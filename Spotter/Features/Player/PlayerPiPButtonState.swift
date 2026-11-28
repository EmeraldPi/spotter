import Foundation

/// What the Picture in Picture control shows. Exit stays available while the window is up, even if the system
/// momentarily reports Picture in Picture as not possible, so a viewer can always close it.
struct PlayerPiPButtonState: Equatable {
    let title: String
    let value: String
    let systemImage: String
    let identifier: String
    let isEnabled: Bool

    static func make(isPossible: Bool, isActive: Bool) -> PlayerPiPButtonState {
        if isActive {
            return PlayerPiPButtonState(
                title: "Picture in Picture", value: "Exit", systemImage: "pip.exit", identifier: "pip.exit",
                isEnabled: true)
        }
        if isPossible {
            return PlayerPiPButtonState(
                title: "Picture in Picture", value: "Enter", systemImage: "pip.enter", identifier: "pip.enter",
                isEnabled: true)
        }
        return PlayerPiPButtonState(
            title: "Picture in Picture", value: "Unavailable", systemImage: "pip", identifier: "pip.unavailable",
            isEnabled: false)
    }
}
