import QuartzCore
import UIKit

/// Pure scroll decision for the tab bar, kept separate from UIKit so it is unit-testable.
/// The bar is visible at rest (scroll at the top, including bounce) and disappears as soon as
/// the selected tab's content is scrolled past a minimal epsilon; it returns at the top.
/// Focus movement alone never hides it (owner reversal, 2026-12-27).
enum TVTabBarFadePolicy {
    /// Content offsets at or below this count as "at the top" (bounce overscroll is negative).
    static let scrollTopEpsilon: CGFloat = 1
    /// Mask fade duration for the manual fallback; the native registration animates itself.
    static let fadeDuration: TimeInterval = 0.25

    /// Longer than the system's own focus scrolling, which can override a scroll started with the focus change.
    static let settleDelay: Duration = .milliseconds(500)

    static func isVisible(contentOffsetY: CGFloat) -> Bool {
        contentOffsetY <= scrollTopEpsilon
    }

    /// The offset that finishes a scroll to the top, or nil when the list already rests there (bounce included).
    static func topOffsetToRestore(contentOffsetY: CGFloat, topInset: CGFloat) -> CGFloat? {
        contentOffsetY > -topInset + scrollTopEpsilon ? -topInset : nil
    }

    /// Manual-fallback animation: instant under Reduce Motion or Reduce Transparency.
    static func animationDuration(reduceMotion: Bool, reduceTransparency: Bool) -> TimeInterval {
        (reduceMotion || reduceTransparency) ? 0 : fadeDuration
    }
}

/// Hides the native TabView tab bar while the selected tab's content is scrolled and shows it
/// again at the scroll top. Focus alone never hides it.
///
/// Preferred mechanism is Apple's native registration,
/// `UIViewController.setContentScrollView(_:for:)` (tvOS 15+; the older
/// `tabBarObservedScrollView` property is deprecated in its favor): when a containing
/// `UITabBarController` exists, registration happens on its `selectedViewController` (the
/// direct tab child) with the resolved scroll view — including pushed-detail scroll views,
/// whose own hosting VC UIKit ignores (owner-log-proven) — and the system slides the bar
/// away with the scroll itself. Only with no tab bar controller at all does the manual
/// fallback engage: stored `contentOffset` KVO (no polling) plus the mask below, evaluated
/// immediately on attach. Independently, focus landing on the topmost focusable item
/// scrolls the registered scroller to its minimum offset (system-derived target
/// −adjustedContentInset.top) so Up can always regain scroll-top and the tab bar.
///
/// At every registration the key window, the actual visible top `UITabBar`, the frontmost
/// full-screen `UIScrollView` outside the bar subtree in the selected tab, and its owner view
/// controller (public responder chain) are re-resolved fresh; registration is refreshed on
/// start, on application/scene activation, and on tab-selection change.
///
/// The fallback mask animates a `CALayer` mask's opacity: the bar view's own alpha, layout,
/// and hierarchy are untouched (a zero-alpha or hidden view would drop focus eligibility, a
/// masked one does not), and any pre-existing mask is saved and restored. Deliberately no
/// representable view: any extra UIKit view hung off the TabView changes where focus lands
/// when a focused element disappears (Stop All → "Browse Games" landed on the tab), so this
/// controller only reads public state and registers public scroll-view APIs.
@MainActor final class TVTabBarFadeController {
    private enum RegistrationMode { case native, manual }

    private var observers: [NSObjectProtocol] = []
    private weak var cachedTabBar: UITabBar?
    private weak var registeredScrollView: UIScrollView?
    private weak var registeredOwner: UIViewController?
    private weak var registeredNativeTarget: UIViewController?
    private var registrationMode: RegistrationMode?
    private var offsetObservation: NSKeyValueObservation?

    private var hideMask: CALayer?
    private var preservedMask: CALayer?
    private var maskRestoreTask: Task<Void, Never>?
    private var appliedVisible: Bool?
    private var visibilityGeneration = 0
    private var settleTask: Task<Void, Never>?

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        // Focus updates are a re-resolution trigger only (pushing/popping a detail changes
        // the visible scroll view with no selection change); they never hide the bar — only
        // the scroll offset decides visibility. Activation covers startup races.
        observers.append(center.addObserver(
            forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.focusChanged() }
        })
        for name in [
            UIApplication.didBecomeActiveNotification,
            UIScene.didActivateNotification,
        ] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRegistration() }
            })
        }
        refreshRegistration()
    }

    /// Scrolls the currently registered scroll view fully to its minimum offset
    /// (−adjustedContentInset.top — system-derived, already reflecting contentMargins;
    /// no pixel constants). Called from SwiftUI first-row focus reporting: focus-driven
    /// scrolling otherwise settles the first row at the frame edge (owner-log-proven:
    /// offset stuck ≈105 vs min −217.5), so the in-scroll title never reappears, the bar
    /// stays hidden, and Up has no path back. Focus only ever scrolls toward the top;
    /// visibility still follows the offset alone.
    ///
    /// Checked again once the system's focus scrolling has settled, if focus is still on the same item: the bar moves
    /// one-for-one with the scroll, so a list stopped 44 pt short leaves the bar 44 pt too high.
    func scrollToTop() {
        finishScrollToTop()
        settleTask?.cancel()
        guard let item = focusedItem else { return }
        settleTask = Task { [weak self, weak item] in
            try? await Task.sleep(for: TVTabBarFadePolicy.settleDelay)
            guard !Task.isCancelled, let self, let item, self.focusedItem === item else { return }
            self.finishScrollToTop()
        }
    }

    private func finishScrollToTop() {
        guard let scrollView = registeredScrollView,
              let top = TVTabBarFadePolicy.topOffsetToRestore(
                contentOffsetY: scrollView.contentOffset.y, topInset: scrollView.adjustedContentInset.top)
        else { return }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: true)
        if registrationMode == .manual { evaluateScrollVisibility(for: scrollView) }
    }

    /// Focus on the tab bar means the content must rest at its top, or the bar stays shifted.
    private func focusChanged() {
        refreshRegistration()
        guard let window = keyWindow, let tabBar = resolvedTabBar(in: window),
              let view = focusedItem as? UIView, view.isDescendant(of: tabBar) else { return }
        scrollToTop()
    }

    private var focusedItem: (any UIFocusItem)? {
        keyWindow.flatMap { UIFocusSystem.focusSystem(for: $0)?.focusedItem }
    }

    func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        clearRegistration()
        settleTask?.cancel()
        settleTask = nil
        maskRestoreTask?.cancel()
        maskRestoreTask = nil
        visibilityGeneration += 1
        appliedVisible = nil
        if let cachedTabBar { restoreMask(on: cachedTabBar) }
    }

    /// Re-resolves and re-registers for the newly selected tab (called from TVRootView).
    func selectionChanged() {
        refreshRegistration()
    }

    /// (Re)registers the selected tab's scroll view with the preferred mechanism. Re-registering
    /// the same scroll view only re-evaluates its current offset (manual mode).
    func refreshRegistration() {
        guard let window = keyWindow,
              let tabBar = resolvedTabBar(in: window),
              let scrollView = resolvedContentScrollView(in: window, excluding: tabBar) else {
            clearRegistration()
            restoreBarIfHidden()
            return
        }
        let owner = ownerViewController(of: scrollView)
        let tabBarController = owner?.tabBarController ?? tabBarControllerInChain(of: tabBar)
        if scrollView === registeredScrollView, owner === registeredOwner {
            if registrationMode == .manual { evaluateScrollVisibility(for: scrollView) }
            return
        }
        clearRegistration()
        // A mode switch must not leave a manual mask hiding the bar from the native path
        // (pop back to a tab root) or a stale state behind: restore visible first.
        restoreBarIfHidden()
        registeredScrollView = scrollView
        registeredOwner = owner
        if let tabBarController, let selected = tabBarController.selectedViewController {
            // Register on the direct tab child with the resolved scroll view — including
            // pushed-detail scroll views, whose own hosting VC UIKit ignores (owner-log-proven).
            registrationMode = .native
            registeredNativeTarget = selected
            selected.setContentScrollView(scrollView, for: .top)
        } else {
            registrationMode = .manual
            offsetObservation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] object, _ in
                Task { @MainActor in self?.evaluateScrollVisibility(for: object) }
            }
        }
    }

    /// Clears any native registration and manual observation (not the mask; callers restore it).
    private func clearRegistration() {
        if registrationMode == .native {
            registeredNativeTarget?.setContentScrollView(nil, for: .top)
        }
        offsetObservation?.invalidate()
        offsetObservation = nil
        registrationMode = nil
        registeredScrollView = nil
        registeredOwner = nil
        registeredNativeTarget = nil
    }

    private func restoreBarIfHidden() {
        guard appliedVisible == false, let cachedTabBar else { return }
        applyVisibility(true, to: cachedTabBar, duration: 0)
    }

    private func evaluateScrollVisibility(for scrollView: UIScrollView) {
        guard let window = keyWindow, let tabBar = resolvedTabBar(in: window) else { return }
        let visible = TVTabBarFadePolicy.isVisible(contentOffsetY: scrollView.contentOffset.y)
        let duration = TVTabBarFadePolicy.animationDuration(
            reduceMotion: UIAccessibility.isReduceMotionEnabled,
            reduceTransparency: UIAccessibility.isReduceTransparencyEnabled)
        applyVisibility(visible, to: tabBar, duration: duration)
    }

    /// Manual-fallback visibility: `duration == 0` switches instantly (Reduce Motion/Transparency).
    private func applyVisibility(_ visible: Bool, to view: UIView, duration: TimeInterval) {
        guard appliedVisible != visible else { return }
        appliedVisible = visible
        visibilityGeneration += 1
        let generation = visibilityGeneration
        maskRestoreTask?.cancel()
        maskRestoreTask = nil

        if visible {
            guard let mask = hideMask, view.layer.mask === mask else { return }
            if duration > 0 {
                setMaskOpacity(mask, to: 1, duration: duration)
                maskRestoreTask = Task { [weak self, weak mask] in
                    try? await Task.sleep(for: .seconds(duration))
                    guard let self, let mask, !Task.isCancelled,
                          self.visibilityGeneration == generation, self.appliedVisible == true else { return }
                    self.restoreMask(on: view, expectedMask: mask)
                }
            } else {
                restoreMask(on: view, expectedMask: mask)
            }
        } else if duration > 0 {
            let mask = installHideMask(on: view)
            setMaskOpacity(mask, to: 0, duration: duration)
        } else {
            let mask = installHideMask(on: view)
            mask.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask.opacity = 0
            CATransaction.commit()
        }
    }

    /// The current key window, preferring a foreground-active scene; resolved fresh per evaluation.
    private var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let ordered = scenes.sorted {
            $0.activationState == .foregroundActive && $1.activationState != .foregroundActive
        }
        for scene in ordered {
            if let key = scene.windows.first(where: \.isKeyWindow) { return key }
        }
        return ordered.first?.windows.first
    }

    /// The `UITabBarController` on `view`'s responder chain, if any (fallback resolution
    /// when the scroll-view owner itself reports none).
    private func tabBarControllerInChain(of view: UIView) -> UITabBarController? {
        var responder: UIResponder? = view
        while let candidate = responder {
            if let controller = candidate as? UITabBarController { return controller }
            responder = candidate.next
        }
        return nil
    }

    /// The first view controller on the responder chain of `view` (its owner), if any.
    private func ownerViewController(of view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let candidate = responder {
            if let controller = candidate as? UIViewController { return controller }
            responder = candidate.next
        }
        return nil
    }

    /// The selected tab's scroll view: among visible `UIScrollView`s in the key window outside
    /// the tab-bar subtree, prefer one with a positive vertical scrollable range (largest
    /// range wins; ties by largest area, then frontmost). Scrollable range identifies the real
    /// scroller regardless of hierarchy: UIKit table wrappers sit inside the real table and
    /// never scroll (content == bounds), and SwiftUI nests horizontal strips inside the real
    /// vertical scroller (owner-log-proven). No vertical range anywhere falls back to largest
    /// area/frontmost so horizontal-only screens keep working.
    private func resolvedContentScrollView(in window: UIWindow, excluding tabBar: UITabBar) -> UIScrollView? {
        var candidates: [UIScrollView] = []
        var stack: [UIView] = [window]
        while let candidate = stack.popLast() {
            if let scrollView = candidate as? UIScrollView,
               !scrollView.isDescendant(of: tabBar),
               !scrollView.isHidden, scrollView.alpha > 0,
               scrollView.bounds.width > 0, scrollView.bounds.height > 0,
               scrollView.window === window {
                candidates.append(scrollView)
            }
            stack.append(contentsOf: candidate.subviews)
        }
        let scrollable = candidates.filter { verticalScrollRange(of: $0) > 0 }
        let pool = scrollable.isEmpty ? candidates : scrollable
        return pool.enumerated().max { lhs, rhs in
            let lhsRange = verticalScrollRange(of: lhs.element)
            let rhsRange = verticalScrollRange(of: rhs.element)
            if lhsRange != rhsRange { return lhsRange < rhsRange }
            let lhsArea = lhs.element.bounds.width * lhs.element.bounds.height
            let rhsArea = rhs.element.bounds.width * rhs.element.bounds.height
            return lhsArea != rhsArea ? lhsArea < rhsArea : lhs.offset > rhs.offset
        }?.element
    }

    /// How far the scroll view can travel vertically (content vs bounds plus content insets).
    private func verticalScrollRange(of scrollView: UIScrollView) -> CGFloat {
        max(0, scrollView.contentSize.height - scrollView.bounds.height
            + scrollView.adjustedContentInset.top + scrollView.adjustedContentInset.bottom)
    }

    /// The actual visible system tab bar in the key window, re-resolved at every evaluation:
    /// among public-type `UITabBar`s in the window, visible ones (not hidden, opaque, laid out,
    /// in this window) win, then the highest one (the tvOS top bar), then the frontmost.
    private func resolvedTabBar(in window: UIWindow) -> UITabBar? {
        var bars: [UITabBar] = []
        var stack: [UIView] = [window]
        while let candidate = stack.popLast() {
            if let bar = candidate as? UITabBar { bars.append(bar) }
            stack.append(contentsOf: candidate.subviews)
        }
        guard !bars.isEmpty else { return nil }
        let visible = bars.filter {
            !$0.isHidden && $0.alpha > 0 && $0.bounds.width > 0 && $0.bounds.height > 0 && $0.window === window
        }
        let candidates = visible.isEmpty ? bars : visible
        let chosen = candidates.enumerated().min { lhs, rhs in
            let lhsY = lhs.element.convert(lhs.element.bounds.origin, to: nil).y
            let rhsY = rhs.element.convert(rhs.element.bounds.origin, to: nil).y
            return lhsY != rhsY ? lhsY < rhsY : lhs.offset < rhs.offset
        }?.element
        if let chosen { cachedTabBar = chosen }
        return chosen
    }

    /// Installs (or reuses) an opaque mask layer oversized past the bounds, so the rendering stays
    /// fully masked even if the bar resizes while hidden. A pre-existing mask is preserved once.
    private func installHideMask(on view: UIView) -> CALayer {
        if let hideMask, view.layer.mask === hideMask {
            updateMaskFrame(hideMask, for: view)
            return hideMask
        }
        if let existing = view.layer.mask { preservedMask = existing }
        let mask = CALayer()
        mask.name = "spotter.tabBarHideMask"
        mask.backgroundColor = UIColor.black.cgColor
        updateMaskFrame(mask, for: view)
        hideMask = mask
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.mask = mask
        CATransaction.commit()
        return mask
    }

    private func updateMaskFrame(_ mask: CALayer, for view: UIView) {
        let margin: CGFloat = 1024
        mask.frame = CGRect(
            x: -margin, y: -margin,
            width: view.bounds.width + margin * 2,
            height: view.bounds.height + margin * 2)
    }

    /// Animates the mask opacity from its currently displayed value (rapid-reversal safe).
    private func setMaskOpacity(_ mask: CALayer, to target: Float, duration: TimeInterval) {
        let displayed = mask.presentation()?.opacity ?? mask.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.opacity = target
        CATransaction.commit()
        mask.removeAnimation(forKey: "spotter.tabBarVisibility")
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = displayed
        animation.toValue = target
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.isRemovedOnCompletion = true
        mask.add(animation, forKey: "spotter.tabBarVisibility")
    }

    /// Restores the preserved mask (or none) — but only while our mask is still installed, so a
    /// mask the system set meanwhile is never overwritten.
    private func restoreMask(on view: UIView, expectedMask: CALayer? = nil) {
        let mask = expectedMask ?? hideMask
        guard let mask, view.layer.mask === mask else {
            if expectedMask == nil { hideMask = nil; preservedMask = nil }
            return
        }
        mask.removeAllAnimations()
        view.layer.mask = preservedMask
        hideMask = nil
        preservedMask = nil
    }
}
