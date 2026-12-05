import CloudSync
import Foundation
import Testing
@testable import SpotterTV

/// The tvOS iCloud section's state seam: it reads the coordinator (never optimistic state of its own), and the DEBUG demo
/// mutates only a local snapshot so the remote can exercise click-to-flip and "Use" without touching iCloud.
@MainActor
@Suite struct TVSyncSectionTests {
    private func liveCoordinator() -> SyncCoordinator { SyncPreviewData.coordinator() }

    @Test func liveStateReadsTheCoordinator() {
        let coordinator = liveCoordinator()
        let model = TVSyncSectionModel(demo: nil)
        let state = model.state(live: coordinator)
        #expect(state.isEnabled == coordinator.isEnabled)
        #expect(state.availability == coordinator.availability)
        #expect(state.conflicts == coordinator.conflicts)
    }

    @Test func liveToggleDoesNotInventState() async {
        // The inert (demo/test-host) coordinator ignores the request, so the section must keep reading what it says.
        let coordinator = liveCoordinator()
        let model = TVSyncSectionModel(demo: nil)
        let before = model.state(live: coordinator)
        await model.toggle(live: coordinator)
        #expect(model.state(live: coordinator) == before)
    }

    @Test func demoClickFlipsOnToOffAndBack() async {
        let coordinator = liveCoordinator()
        let model = TVSyncSectionModel(demo: SyncPreviewData.snapshot(for: .conflict))
        #expect(model.state(live: coordinator).isEnabled)
        #expect(SyncStatusPresentation.toggleValue(isOn: model.state(live: coordinator).isEnabled) == "On")
        await model.toggle(live: coordinator)
        let off = model.state(live: coordinator)
        #expect(!off.isEnabled)
        #expect(off.availability == .disabled)
        #expect(SyncStatusPresentation.toggleValue(isOn: off.isEnabled) == "Off")
        await model.toggle(live: coordinator)
        #expect(model.state(live: coordinator).isEnabled)
    }

    @Test func demoUseOtherAndKeepEachRemoveOnlyThatRow() async {
        let coordinator = liveCoordinator()
        let first = SyncPreviewData.conflict
        let second = SyncConflict(
            sourceID: first.sourceID, field: .name, kept: "A", other: "B", detectedAt: first.detectedAt)
        let model = TVSyncSectionModel(
            demo: SyncSettingsSnapshot(isEnabled: true, availability: .syncing, conflicts: [first, second]))
        await model.resolve(first, useOther: true, live: coordinator)
        #expect(model.state(live: coordinator).conflicts == [second])
        await model.resolve(second, useOther: false, live: coordinator)
        #expect(model.state(live: coordinator).conflicts.isEmpty)
    }

    @Test func demoNeverTouchesTheCoordinator() async {
        let coordinator = liveCoordinator()
        let before = (coordinator.isEnabled, coordinator.conflicts)
        let model = TVSyncSectionModel(demo: SyncPreviewData.snapshot(for: .conflict))
        await model.toggle(live: coordinator)
        await model.resolve(SyncPreviewData.conflict, useOther: true, live: coordinator)
        #expect(coordinator.isEnabled == before.0)
        #expect(coordinator.conflicts == before.1)
    }

    @Test func footerAndConflictCopyComeFromTheSharedPresentation() {
        let conflict = SyncPreviewData.conflict
        #expect(SyncStatusPresentation.conflictText(conflict, sourceName: "Home").contains("panel.example.com"))
        #expect(!SyncStatusPresentation.conflictText(conflict, sourceName: "Home").contains("hunter2"))
        #expect(TVSyncSection.footerText(for: SyncPreviewData.snapshot(for: .off)).contains("Off on this device."))
        #expect(TVSyncSection.footerText(for: SyncPreviewData.snapshot(for: .off)).contains(SyncStatusPresentation.offNote))
        #expect(!TVSyncSection.footerText(for: SyncPreviewData.snapshot(for: .quota)).contains(SyncStatusPresentation.offNote))
    }
}
