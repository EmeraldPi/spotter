/// Pure rules for what the Multiview tab shows alongside the auto-hiding chrome.
public enum MultiviewChromePolicy {
    /// The tab bar fades with the chrome, but is never hidden with nothing on screen to tap, nor while VoiceOver
    /// runs (no way to tap the empty canvas to bring it back).
    public static func showsTabBar(hasTiles: Bool, chromeVisible: Bool, voiceOverEnabled: Bool) -> Bool {
        !hasTiles || chromeVisible || voiceOverEnabled
    }
}
