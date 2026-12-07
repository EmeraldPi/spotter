import CloudSync
import Foundation

/// Pure projection of a redacted sync snapshot into display sections. Only counts, fixed key names, reason classes
/// and timestamps are used; no record, secret, URL or Error is ever interpolated.
///
/// OWNER COPY REVIEW: every string in this file is new, unreviewed copy.
enum SyncDiagnosticsPresentation {
    static let screenTitle = "Sync Diagnostics"
    static let statusTitle = "Status"
    static let localStateTitle = "Local state"
    static let keyValueTitle = "iCloud Key-Value Store"
    static let transportTitle = "Secrets transport"
    static let noKeysText = "None present yet."
    static let notAttemptedText = "Not attempted yet"
    static let neverText = "Never"
    static let yesText = "Yes"
    static let noText = "No"
    static let signedInText = "Signed in to iCloud"
    static let signedOutText = "Not signed in"
    static let handshakeSeenText = "Seen"
    static let handshakeWaitingText = "Not seen"
    static let handshakeNotNeededText = "Not needed"
    static let contactWaitingText = "Waiting for iCloud"
    static let contactInitialSyncText = "Handshake received"
    static let contactSignalText = "Change received"
    static let contactCachedText = "Found iCloud data on this device"
    static let contactSettledText = "Wait elapsed without an iCloud signal"
    static let containerText = "Container iCloud.com.emeraldpi.spotter"
    static let environmentText =
        "TestFlight and App Store builds use the production CloudKit environment. Development builds use development."
    static let waitingFooter =
        "Sync has not heard from iCloud yet. If this persists, check that this device is signed in to iCloud with iCloud Drive on, has a working network path to Apple (no VPN or content filter blocking it), then relaunch Spotter. Your data stays on this device meanwhile."

    static func sections(for snapshot: SyncDiagnosticsSnapshot, locale: Locale, timeZone: TimeZone) -> [SyncDiagnosticsSection] {
        [
            SyncDiagnosticsSection(
                title: statusTitle,
                rows: [
                    row("Sync with iCloud", snapshot.isEnabled ? "On" : "Off"),
                    row("Status", SyncStatusPresentation.footer(availability: snapshot.availability)),
                    row("iCloud account", snapshot.accountSignedIn ? signedInText : signedOutText),
                    row(
                        "First iCloud handshake",
                        handshakeText(snapshot)),
                    row("Cloud contact", contactText(snapshot.cloudContact)),
                    row("Last synced", lastSyncedText(snapshot.lastSyncedAt, locale: locale, timeZone: timeZone)),
                ],
                footer: showsWaitingHelp(snapshot) ? waitingFooter : nil),
            SyncDiagnosticsSection(
                title: localStateTitle,
                rows: [
                    row("Local changes pending", snapshot.localChangesPending ? yesText : noText),
                    row("Deferred remote changes", "\(snapshot.deferredRemoteChanges)"),
                    row("Synced list waiting to land", snapshot.syncedListPendingDelivery ? yesText : noText),
                    row("Sources waiting for credentials", "\(snapshot.sourcesAwaitingCredentials)"),
                    row("Secret uploads waiting", "\(snapshot.uploadsWaiting)"),
                    row("Open conflicts", "\(snapshot.openConflicts)"),
                    row("Restored from cloud at launch", snapshot.restoredFromCloud ? yesText : noText),
                    row("Push held after account switch", snapshot.pushHeld ? yesText : noText),
                ],
                footer: nil),
            SyncDiagnosticsSection(
                title: keyValueTitle,
                rows: [
                    row("Keys present locally", keysText(snapshot.kvsKeysPresent)),
                    row("System accepted sync requests", acceptedText(snapshot.kvsSynchronizeAccepted)),
                    row(
                        "Last key-value signal",
                        signalText(snapshot.lastKVSNotification, locale: locale, timeZone: timeZone)),
                    row(
                        "Last sync request",
                        syncRequestText(
                            snapshot.kvsSynchronizeAccepted, at: snapshot.lastSynchronizeAt,
                            locale: locale, timeZone: timeZone)),
                ],
                footer: nil),
            SyncDiagnosticsSection(
                title: transportTitle,
                rows: [
                    row("Last secrets fetch", callText(snapshot.lastFetch, locale: locale, timeZone: timeZone)),
                    row("Last push subscription", callText(snapshot.lastSubscribe, locale: locale, timeZone: timeZone)),
                    row("CloudKit container", containerText),
                    row("CloudKit environment", environmentText),
                ],
                footer: nil),
        ]
    }

    static func showsWaitingHelp(_ snapshot: SyncDiagnosticsSnapshot) -> Bool {
        snapshot.isEnabled && snapshot.accountSignedIn && snapshot.cloudContact == nil
    }

    static func contactText(_ reason: SyncContactReason?) -> String {
        switch reason {
        case .initialSync: contactInitialSyncText
        case .signal: contactSignalText
        case .cachedContent: contactCachedText
        case .settled: contactSettledText
        case nil: contactWaitingText
        }
    }

    /// The handshake is the record of one specific signal. A device that found iCloud another way (cache,
    /// change, settled wait) is healthy without ever seeing it, so the row says so instead of "Not seen".
    /// With no contact at all it still reads "Not seen" alongside the waiting help below.
    private static func handshakeText(_ snapshot: SyncDiagnosticsSnapshot) -> String {
        if snapshot.initialSyncSeen { return handshakeSeenText }
        if snapshot.cloudContact != nil { return handshakeNotNeededText }
        return handshakeWaitingText
    }

    private static func row(_ title: String, _ detail: String) -> SyncDiagnosticsRow {
        SyncDiagnosticsRow(title: title, detail: detail)
    }

    private static func lastSyncedText(_ date: Date?, locale: Locale, timeZone: TimeZone) -> String {
        guard let date else { return neverText }
        return "Up to date · " + date.formatted(
            Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide).locale(locale))
    }

    private static func keysText(_ keys: [String]) -> String {
        guard !keys.isEmpty else { return noKeysText }
        return "\(keys.count) of \(SyncKeys.all.count) present: " + keys.sorted().joined(separator: ", ")
    }

    private static func acceptedText(_ accepted: Bool?) -> String {
        guard let accepted else { return notAttemptedText }
        return accepted ? yesText : noText
    }

    private static func signalText(_ record: KVSNotificationRecord?, locale: Locale, timeZone: TimeZone) -> String {
        guard let record else { return "No signal received yet" }
        let kind = KVSNotificationRecord.reasonName(for: record.reasonCode)
            ?? "Unrecognized signal (code \(record.reasonCode.map(String.init(describing:)) ?? "missing"))"
        return "\(kind) · \(record.keyCount) keys · " + timestampText(record.at, locale: locale, timeZone: timeZone)
    }

    private static func syncRequestText(_ accepted: Bool?, at date: Date?, locale: Locale, timeZone: TimeZone) -> String {
        guard let accepted else { return notAttemptedText }
        guard let date else { return accepted ? yesText : noText }
        return (accepted ? yesText : noText) + " · " + timestampText(date, locale: locale, timeZone: timeZone)
    }

    private static func callText(_ report: SyncCloudCallReport?, locale: Locale, timeZone: TimeZone) -> String {
        switch report {
        case .none: return neverText
        case .fetched(let count, let at):
            return "\(count) records · " + timestampText(at, locale: locale, timeZone: timeZone)
        case .subscribed(let at):
            return "Registered · " + timestampText(at, locale: locale, timeZone: timeZone)
        case .failed(let reason, let code, let at):
            return reasonText(reason) + " · " + code + " · " + timestampText(at, locale: locale, timeZone: timeZone)
        }
    }

    private static func reasonText(_ reason: SecretsTransportError.Reason) -> String {
        switch reason {
        case .noAccount: "No iCloud account"
        case .quotaExceeded: "iCloud storage full"
        case .network: "Network or service unavailable"
        case .other: "Failed"
        }
    }

    private static func timestampText(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale, timeZone: timeZone))
    }
}
