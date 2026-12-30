import Foundation
import Testing
@testable import SpotterTV

/// The pure tab-bar scroll policy: visible at the scroll top (including bounce) and within the
/// epsilon, hidden once scrolled past it, and the manual fallback switch is instant under
/// either accessibility setting. No rendered, hosted, or OCR probes: tvOS UI behavior is
/// verified by non-UI unit tests and manual owner checks only.
struct TVTabBarFadePolicyTests {
    @Test func barStaysVisibleAtTheScrollTop() {
        #expect(TVTabBarFadePolicy.isVisible(contentOffsetY: -40))
        #expect(TVTabBarFadePolicy.isVisible(contentOffsetY: 0))
        #expect(TVTabBarFadePolicy.isVisible(contentOffsetY: TVTabBarFadePolicy.scrollTopEpsilon))
    }

    /// The system moves the bar one-for-one with the scroll, so stopping 44 pt short leaves the bar 44 pt too high.
    @Test func aListThatStopsShortOfTheTopIsScrolledTheRestOfTheWay() {
        #expect(TVTabBarFadePolicy.topOffsetToRestore(contentOffsetY: -113, topInset: 157) == -157)
        #expect(TVTabBarFadePolicy.topOffsetToRestore(contentOffsetY: 300, topInset: 157) == -157)
    }

    @Test func aListAtTheTopIsLeftAlone() {
        #expect(TVTabBarFadePolicy.topOffsetToRestore(contentOffsetY: -157, topInset: 157) == nil)
        #expect(TVTabBarFadePolicy.topOffsetToRestore(contentOffsetY: -156, topInset: 157) == nil)
        #expect(TVTabBarFadePolicy.topOffsetToRestore(contentOffsetY: -200, topInset: 157) == nil)
    }

    @Test func barHidesOnceScrolledPastTheTop() {
        #expect(!TVTabBarFadePolicy.isVisible(contentOffsetY: TVTabBarFadePolicy.scrollTopEpsilon + 1))
        #expect(!TVTabBarFadePolicy.isVisible(contentOffsetY: 300))
    }

    @Test func accessibilitySettingsMakeTheSwitchInstant() {
        #expect(TVTabBarFadePolicy.animationDuration(reduceMotion: true, reduceTransparency: false) == 0)
        #expect(TVTabBarFadePolicy.animationDuration(reduceMotion: false, reduceTransparency: true) == 0)
        #expect(TVTabBarFadePolicy.animationDuration(reduceMotion: true, reduceTransparency: true) == 0)
        #expect(TVTabBarFadePolicy.animationDuration(reduceMotion: false, reduceTransparency: false) == TVTabBarFadePolicy.fadeDuration)
        #expect(TVTabBarFadePolicy.fadeDuration > 0)
    }
}
