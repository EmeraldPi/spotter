import XCTest

/// Phase 7E Task 15: the per-screen accessibility audit helper (plan §0 Q6, review "Task 15 — make the audit verdict reproducible").
///
/// `run` calls the REAL `performAccessibilityAudit` and keeps every raw issue it reports (attached as text BEFORE any filtering).
/// An issue is excepted only when it matches an entry of `TVAudit.systemExceptions` (observed, reproducible, system-owned
/// chrome; each entry records screen, element discriminator, audit type and reason). Every other issue is an app issue and
/// fails the test. A thrown error is classified, never swallowed: it is neither a pass nor "unsupported" unless it says so.
@MainActor enum TVAudit {
    /// One observed system-owned issue that may be excepted. Empty until an exception is OBSERVED and reproduced (see the
    /// verification record); a tab bar, sheet or keyboard container is not itself an exception.
    struct SystemException {
        let screen: String
        let elementType: XCUIElement.ElementType?
        let identifierOrLabelContains: String
        let auditType: String  // the audit type's raw value, as a string
        let reason: String
    }
    static let systemExceptions: [SystemException] = [
        // Observed on two separate runs (audit1 and audit2, 2026-11-25, tvOS 27.2 simulator): the system `.searchable` field is a
        // `UISearchBarTextField` (element type searchField, labelled with OUR prompt). The audit's heuristic says its text "may be
        // clipped at larger Dynamic Type sizes". The field's text layout is system-owned; our prompt string is not clipped at the
        // default size (the attached screenshot shows it whole). Only this audit type, on this element type, on the Search screen.
        SystemException(
            screen: "search", elementType: .searchField, identifierOrLabelContains: "Search teams, games, channels", auditType: "131072",
            reason: "system UISearchBarTextField 'may be clipped at larger Dynamic Type sizes' (heuristic on a system-owned field)"),
    ]

    /// An app issue the audit reports that this slice does NOT fix (outside the Phase 6 fix boundary: not an unlabeled control, a
    /// gesture-only action, text clipped at the default size or an unreachable control). It is never hidden: every occurrence is
    /// attached as a raw issue, the verdict is `.appIssuesDocumented`, and each entry is an unresolved item in the verification record
    /// and the owner list. Anything not listed here (or in `systemExceptions`) fails the test.
    struct KnownAppIssue {
        let id: String
        let screen: String
        let auditRaw: Int
        let labelPrefix: String
        let reason: String
    }
    static let knownAppIssues: [KnownAppIssue] = [
        KnownAppIssue(
            id: "A1", screen: "disclosure", auditRaw: 8, labelPrefix: "https://github.com/",
            reason: "External URLs are shown as text, never links (7D); the audit calls a bare URL label not human-readable. Unresolved, owner list."),
    ]
    struct RawIssue: CustomStringConvertible {
        let auditType: String
        let auditRaw: Int
        let summary: String
        let detail: String
        let elementType: XCUIElement.ElementType
        let identifier: String
        let label: String
        let frame: CGRect
        var description: String {
            "[\(auditType)] \(summary) | type=\(elementType.rawValue) id='\(identifier)' label='\(label)' frame=\(frame.integral) | \(detail)"
        }
    }

    enum Verdict {
        case clean
        case appIssues([RawIssue])
        case appIssuesDocumented([RawIssue])
        case systemOnly([RawIssue])
        case unsupported(String)
        case failedToRun(String)
    }

    @discardableResult
    static func run(_ test: XCTestCase, _ app: XCUIApplication, screen: String, file: StaticString = #filePath, line: UInt = #line) -> Verdict {
        var raw: [RawIssue] = []
        var thrown: String?
        let started = Date()
        do {
            try app.performAccessibilityAudit { issue in
                let element = issue.element
                raw.append(
                    RawIssue(
                        auditType: String(describing: issue.auditType), auditRaw: Int(issue.auditType.rawValue), summary: issue.compactDescription,
                        detail: issue.detailedDescription, elementType: element?.elementType ?? .any,
                        identifier: element?.identifier ?? "", label: element?.label ?? "", frame: element?.frame ?? .zero))
                return true  // collect everything; classification (and failure) happens below, after the raw record is kept
            }
        } catch {
            thrown = "\(error)"
        }
        let attachment = XCTAttachment(string: "screen: \(screen)\nthrown: \(thrown ?? "none")\nduration: \(String(format: "%.1f", Date().timeIntervalSince(started))) s\nraw issues: \(raw.count)\n" + raw.map(\.description).joined(separator: "\n"))
        attachment.name = "audit-raw-\(screen)"
        attachment.lifetime = .keepAlways
        test.add(attachment)

        if let thrown {
            let lower = thrown.lowercased()
            if lower.contains("unsupported") || lower.contains("not supported") || lower.contains("not available") {
                XCTFail("performAccessibilityAudit reports unsupported on \(screen): \(thrown)", file: file, line: line)
                return .unsupported(thrown)
            }
            XCTFail("performAccessibilityAudit threw on \(screen) (neither a pass nor 'unsupported'): \(thrown)", file: file, line: line)
            return .failedToRun(thrown)
        }
        var system: [RawIssue] = [], known: [RawIssue] = [], unexplained: [RawIssue] = []
        for issue in raw {
            if isException(issue, screen: screen) { system.append(issue) }
            else if isKnownAppIssue(issue, screen: screen) { known.append(issue) }
            else { unexplained.append(issue) }
        }
        if !unexplained.isEmpty {
            XCTFail("\(screen): \(unexplained.count) accessibility issue(s): \(unexplained.map(\.description))", file: file, line: line)
            return .appIssues(unexplained)
        }
        if !known.isEmpty { return .appIssuesDocumented(known) }
        return system.isEmpty ? .clean : .systemOnly(system)
    }

    private static func isKnownAppIssue(_ issue: RawIssue, screen: String) -> Bool {
        knownAppIssues.contains { $0.screen == screen && $0.auditRaw == issue.auditRaw && issue.label.hasPrefix($0.labelPrefix) }
    }

    private static func isException(_ issue: RawIssue, screen: String) -> Bool {
        systemExceptions.contains {
            $0.screen == screen && $0.auditType == String(issue.auditRaw)
                && ($0.elementType == nil || $0.elementType == issue.elementType)
                && (issue.identifier.contains($0.identifierOrLabelContains) || issue.label.contains($0.identifierOrLabelContains))
        }
    }

    // MARK: Screen check = real audit + what was audited + (only when the audit could not cover the screen) the fallback

    /// True when an element matching `name` by label, identifier or label prefix exists (what the audit actually saw).
    private static func exists(_ app: XCUIApplication, _ name: String) -> Bool {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR identifier == %@ OR label CONTAINS %@", name, name, name)).firstMatch.exists
    }

    /// Runs the audit, then proves what was on screen (`controls` are the expected app controls/destinations of the fixture) and
    /// the label sweep. When the audit was system-only or unsupported, also walks to each `reach` target by bounded focus moves.
    /// A sweep sees only what AX exposes, so the `controls` list is the thing that can fail for a MISSING control.
    @discardableResult
    static func check(
        _ test: XCTestCase, _ app: XCUIApplication, screen: String, controls: [String], reach: [String] = [],
        sweepMinimum: Int = 1, controlsAfterAudit: Bool = true, file: StaticString = #filePath, line: UInt = #line
    ) -> Verdict {
        TVUI.attach(test, "audit-\(screen)")
        // What is on screen BEFORE the audit (so the audit is known to have had these controls to look at).
        for control in controls {
            XCTAssertTrue(exists(app, control), "\(screen): expected control '\(control)' is not exposed before the audit", file: file, line: line)
        }
        let verdict = run(test, app, screen: screen, file: file, line: line)
        var stillThere: [String] = []
        for control in controls where exists(app, control) { stillThere.append(control) }
        if controlsAfterAudit {
            for control in controls {
                XCTAssertTrue(stillThere.contains(control), "\(screen): expected control '\(control)' is not exposed after the audit", file: file, line: line)
            }
            TVUI.assertEveryControlIsLabeled(app, minimum: sweepMinimum, file: file, line: line)
        }
        switch verdict {
        case .systemOnly, .unsupported:
            for target in reach {
                let found = TVUI.focus(in: app, groups: [(.down, 12), (.up, 12), (.right, 4), (.left, 4)]) {
                    $0.label == target || $0.label.hasPrefix(target) || $0.identifier == target
                        || TVUI.focusedRow(app, prefix: target)?.identifier.hasPrefix(target) == true
                }
                XCTAssertNotNil(found, "\(screen): '\(target)' is not reachable by bounded focus moves", file: file, line: line)
            }
        default: break
        }
        let note = XCTAttachment(string: "screen: \(screen)\nverdict: \(verdict)\ncontrols checked: \(controls)\ncontrols still exposed after the audit: \(stillThere)\nreach targets: \(reach)")
        note.name = "audit-verdict-\(screen)"
        note.lifetime = .keepAlways
        test.add(note)
        return verdict
    }
}
