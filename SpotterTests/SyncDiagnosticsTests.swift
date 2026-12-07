import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Pins for the Sync diagnostics screen: the stuck-first-handshake state from the owner device, the joined state,
/// redacted transport outcomes, and the no-secrets invariant over every formatted string.
@MainActor
struct SyncDiagnosticsTests {
    private func strings(_ snapshot: SyncDiagnosticsSnapshot) -> [String] {
        SyncDiagnosticsPresentation.sections(for: snapshot, locale: Locale(identifier: "en_US"), timeZone: .gmt)
            .flatMap { [$0.title, $0.footer].compactMap { $0 } + $0.rows.flatMap { [$0.title, $0.detail] } }
    }

    @Test func waitingOnTheFirstHandshakeReadsAsSyncingWithHelp() async {
        let cloud = InMemoryCloud()
        let device = SyncTestDevice(
            cloud: cloud, secretsCloud: InMemorySecretsCloud(),
            synthesizesInitialSync: false, cloudInitialSync: false)
        await device.launch()
        await device.coordinator.setEnabled(true)

        let snapshot = await device.coordinator.diagnosticsSnapshot()
        #expect(snapshot.isEnabled)
        #expect(snapshot.availability == .syncing)
        #expect(snapshot.accountSignedIn)
        #expect(!snapshot.initialSyncSeen)
        #expect(snapshot.cloudContact == nil)
        #expect(snapshot.lastSyncedAt == nil)
        // Nothing ever arrived from the system, but the request went out: the exact stuck-phone shape.
        #expect(snapshot.lastKVSNotification == nil)
        #expect(snapshot.lastSynchronizeAt != nil)
        #expect(SyncDiagnosticsPresentation.showsWaitingHelp(snapshot))
        let text = strings(snapshot).joined(separator: "\n")
        #expect(text.contains(SyncDiagnosticsPresentation.handshakeWaitingText))
        #expect(text.contains(SyncDiagnosticsPresentation.waitingFooter))
        #expect(text.contains("No signal received yet"))
        #expect(text.contains(SyncDiagnosticsPresentation.contactWaitingText))
        // With no contact at all, the handshake row still reads "Not seen" beside the waiting help.
        let waitingRows = SyncDiagnosticsPresentation.sections(
            for: snapshot, locale: Locale(identifier: "en_US"), timeZone: .gmt).flatMap(\.rows)
        #expect(waitingRows.first { $0.title == "First iCloud handshake" }?.detail == SyncDiagnosticsPresentation.handshakeWaitingText)
    }

    @Test func theCloudContactRowNamesEachReasonAndWaitingHelpKeysOnContact() {
        let base = SyncPreviewData.diagnosticsSnapshot(for: .syncing)
        let expected: [(SyncContactReason?, String)] = [
            (.initialSync, "Handshake received"), (.signal, "Change received"),
            (.cachedContent, "Found iCloud data on this device"),
            (.settled, "Wait elapsed without an iCloud signal"), (nil, "Waiting for iCloud"),
        ]
        for (reason, text) in expected {
            var snapshot = base
            snapshot.cloudContact = reason
            let rows = SyncDiagnosticsPresentation.sections(for: snapshot, locale: Locale(identifier: "en_US"), timeZone: .gmt)
                .flatMap(\.rows)
            #expect(rows.first { $0.title == "Cloud contact" }?.detail == text)
            // Waiting help keys on "no contact yet", never on a handshake (a healthy device may never see one).
            #expect(SyncDiagnosticsPresentation.showsWaitingHelp(snapshot) == (reason == nil))
        }
        var handshakeNever = base
        handshakeNever.cloudContact = .cachedContent
        handshakeNever.initialSyncSeen = false
        #expect(!SyncDiagnosticsPresentation.showsWaitingHelp(handshakeNever))
        let rows = SyncDiagnosticsPresentation.sections(
            for: handshakeNever, locale: Locale(identifier: "en_US"), timeZone: .gmt).flatMap(\.rows)
        // Contact arrived another way, so the missing handshake is healthy, not a problem.
        #expect(rows.first { $0.title == "First iCloud handshake" }?.detail == SyncDiagnosticsPresentation.handshakeNotNeededText)
        var signedOut = base
        signedOut.accountSignedIn = false
        #expect(!SyncDiagnosticsPresentation.showsWaitingHelp(signedOut))
    }

    @Test func aDeliveredServerChangeShowsAsTheLastSignal() async throws {
        let cloud = InMemoryCloud()
        let a = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        let b = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        await a.launch()
        await b.launch()
        try await a.add(a.m3u)
        await a.deliver([a, b])

        let snapshot = await b.coordinator.diagnosticsSnapshot()
        #expect(snapshot.lastKVSNotification?.reasonCode == 0)
        #expect((snapshot.lastKVSNotification?.keyCount ?? 0) > 0)
        #expect(snapshot.lastKVSNotification?.at != nil)
        let text = strings(snapshot).joined(separator: "\n")
        #expect(text.contains("server change"))
    }

    @Test func aJoinedDeviceReadsAsUpToDate() async {
        let cloud = InMemoryCloud()
        let device = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        await device.launch()
        await device.coordinator.setEnabled(true)

        let snapshot = await device.coordinator.diagnosticsSnapshot()
        #expect(snapshot.isEnabled)
        #expect(snapshot.initialSyncSeen)
        #expect(snapshot.lastSyncedAt != nil)
        if case .upToDate = snapshot.availability {} else { Issue.record("expected up-to-date, got \(snapshot.availability)") }
        #expect(!SyncDiagnosticsPresentation.showsWaitingHelp(snapshot))
        #expect(snapshot.lastFetch != nil)
        #expect(snapshot.lastSubscribe != nil)
        #expect(snapshot.kvsSynchronizeAccepted == true)
        #expect(snapshot.lastSynchronizeAt != nil)
        // The fake path synthesizes the handshake above the store, so no raw signal was observed.
        #expect(snapshot.lastKVSNotification == nil)
        let text = strings(snapshot).joined(separator: "\n")
        #expect(text.contains("No signal received yet"))
    }

    @Test func aDeviceWithoutATokenButWithCloudKitJoins() async {
        // The tvOS shape: CloudKit reachable, no ubiquity token, so no fingerprint. The empty fingerprint
        // must join cleanly and never read as an account switch.
        let cloud = InMemoryCloud()
        let device = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        device.probe.state = .available(fingerprint: Data())
        await device.launch()
        await device.coordinator.setEnabled(true)

        let snapshot = await device.coordinator.diagnosticsSnapshot()
        #expect(snapshot.accountSignedIn)
        #expect(snapshot.initialSyncSeen)
        if case .upToDate = snapshot.availability {} else { Issue.record("expected up-to-date, got \(snapshot.availability)") }
    }

    @Test func anOfflineTransportRecordsRedactedFetchAndSubscribeFailures() async {
        let cloud = InMemoryCloud()
        let device = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        device.transport.setCondition(.offline)
        await device.launch()

        let snapshot = await device.coordinator.diagnosticsSnapshot()
        if case .failed(let fetchReason, let fetchCode, _) = snapshot.lastFetch {
            #expect(fetchReason == .network)
            #expect(fetchCode.contains("SecretsTransportError"))
        } else {
            Issue.record("expected a failed fetch, got \(String(describing: snapshot.lastFetch))")
        }
        if case .failed(let subscribeReason, let subscribeCode, _) = snapshot.lastSubscribe {
            #expect(subscribeReason == .network)
            #expect(subscribeCode.contains("SecretsTransportError"))
        } else {
            Issue.record("expected a failed subscribe, got \(String(describing: snapshot.lastSubscribe))")
        }
        let text = strings(snapshot).joined(separator: "\n")
        #expect(text.contains("Network or service unavailable"))
    }

    @Test func transportReasonsMapToRedactedClasses() {
        #expect(SyncCoordinator.transportReason(of: .unavailable(.noAccount)) == .noAccount)
        #expect(SyncCoordinator.transportReason(of: .unavailable(.network)) == .network)
        #expect(SyncCoordinator.transportReason(of: .unavailable(.quotaExceeded)) == .quotaExceeded)
        #expect(SyncCoordinator.transportReason(of: .unreadableExisting) == .other)
    }

    @Test func noFormattedStringEverCarriesASecret() async throws {
        let cloud = InMemoryCloud()
        let device = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        await device.launch()
        await device.coordinator.setEnabled(true)
        _ = try await device.add(device.xtream)
        _ = try await device.add(device.m3u)
        await device.flush()

        let snapshot = await device.coordinator.diagnosticsSnapshot()
        let text = strings(snapshot).joined(separator: "\n")
        #expect(!text.contains("pw-secret-1"))
        #expect(!text.contains("tok-secret-2"))
        let reasons: [SyncContactReason?] = [nil, .initialSync, .signal, .cachedContent, .settled]
        let contactStrings = reasons.map { SyncDiagnosticsPresentation.contactText($0) }
        for secret in ["pw-secret-1", "tok-secret-2", "example.com"] {
            #expect(!contactStrings.contains { $0.contains(secret) })
        }
    }
}
