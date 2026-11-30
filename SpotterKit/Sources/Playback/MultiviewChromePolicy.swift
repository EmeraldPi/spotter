/// Pure rules for what the Multiview tab shows alongside the auto-hiding chrome.
public enum MultiviewChromePolicy {
    /// The tab bar fades with the chrome, but is never hidden with nothing on screen to tap, nor while VoiceOver
    /// runs (no way to tap the empty canvas to bring it back).
    public static func showsTabBar(hasTiles: Bool, chromeVisible: Bool, voiceOverEnabled: Bool) -> Bool {
        !hasTiles || chromeVisible || voiceOverEnabled
    }

    /// Tile and toolbar chrome stays shown (and reachable) while VoiceOver runs, since a fade leaves nothing to tap.
    public static func showsChrome(chromeVisible: Bool, voiceOverEnabled: Bool) -> Bool {
        chromeVisible || voiceOverEnabled
    }

    /// Active video keeps dark nav/tab chrome whatever the root appearance; the empty state inherits.
    public static func forcesDarkChrome(hasTiles: Bool) -> Bool { hasTiles }

    /// The audible-tile border only distinguishes tiles from each other, so a lone screen-filling tile has none.
    public static func showsAudibleBorder(tileCount: Int, isAudible: Bool) -> Bool {
        isAudible && tileCount >= 2
    }

    /// What sits behind the whole Multiview screen (including the safe-area bands around the canvas).
    public enum Backdrop: Equatable, Sendable {
        /// Video is on black edge to edge, whatever the root appearance (light, dark or system).
        case black
        /// The empty state inherits the theme background.
        case theme
    }

    public static func backdrop(hasTiles: Bool) -> Backdrop { hasTiles ? .black : .theme }

    /// Base height of every hand-made toolbar glass pill (Stop All and the Grid/Focus toggle), before Dynamic Type
    /// scaling. One value for both, in every size class, so the two pills can never differ in height.
    public static let toolbarPillBaseHeight: Double = 48

    /// Padding that keeps a tile's readout clear of its rounded corners and edge; tiny tiles get a tighter inset.
    public static func tileReadoutInset(tileHeight: Double) -> Double { tileHeight < 120 ? 4 : 6 }
}
