/// Pure rules for what the Multiview tab shows alongside the auto-hiding chrome.
public enum MultiviewChromePolicy {
    /// The tab bar fades with the chrome, but is never hidden with nothing on screen to tap, nor while VoiceOver
    /// runs (no way to tap the empty canvas to bring it back).
    /// On iPhone the control bar replaces it while streams are open, and carries its own way back to Games.
    public static func showsTabBar(
        hasTiles: Bool, chromeVisible: Bool, voiceOverEnabled: Bool, controlBarReplacesTabBar: Bool = false
    ) -> Bool {
        guard hasTiles else { return true }
        return !controlBarReplacesTabBar && (chromeVisible || voiceOverEnabled)
    }

    /// Tile and toolbar chrome stays shown (and reachable) while VoiceOver runs, since a fade leaves nothing to tap.
    public static func showsChrome(chromeVisible: Bool, voiceOverEnabled: Bool) -> Bool {
        chromeVisible || voiceOverEnabled
    }

    /// Active video keeps dark nav/tab chrome whatever the root appearance; the empty state inherits.
    public static func forcesDarkChrome(hasTiles: Bool) -> Bool { hasTiles }

    /// Which tile shows its controls after a tap: the tapped one, or none when its controls were already showing.
    /// Controls that faded with the chrome count as not showing, so the first tap always brings them back.
    public static func controlledTile<ID: Equatable>(tapped: ID, current: ID?, chromeVisible: Bool) -> ID? {
        chromeVisible && current == tapped ? nil : tapped
    }
}
