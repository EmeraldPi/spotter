import CloudSync
import Foundation
import SpotterModels
import Testing

@testable import Spotter

struct SyncStatusPresentationTests {
    private let source = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!)

    private func conflict(_ field: SyncConflictField, kept: String, other: String) -> SyncConflict {
        SyncConflict(sourceID: source, field: field, kept: kept, other: other, detectedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func footerPerAvailability() {
        let f = SyncStatusPresentation.footer(availability:locale:)
        #expect(f(.syncing, Locale(identifier: "en_US")) == "Syncing…")
        #expect(f(.unavailable, Locale(identifier: "en_US"))
            == "iCloud isn't available. Changes are saved on this device and sync when iCloud is back.")
        #expect(f(.problem(.quotaExceeded), Locale(identifier: "en_US")) == "iCloud storage for Spotter is full. Sync is paused.")
        #expect(f(.problem(.newerSchema), Locale(identifier: "en_US"))
            == "A newer Spotter version synced data this version can't read. Update Spotter on this device.")
        #expect(f(.disabled, Locale(identifier: "en_US")) == "Off on this device.")
    }

    @Test func upToDateUsesRelativeTime() {
        let when = Date.now.addingTimeInterval(-7200)
        let text = SyncStatusPresentation.footer(availability: .upToDate(when), locale: Locale(identifier: "en_US"))
        #expect(text.hasPrefix("Up to date · "))
        #expect(text.contains("2 hours ago"))
        let german = SyncStatusPresentation.footer(availability: .upToDate(when), locale: Locale(identifier: "de_DE"))
        #expect(german.hasPrefix("Up to date · "))
        #expect(!german.contains("hours ago"))
    }

    @Test func conflictTextPerField() {
        let c = SyncStatusPresentation.conflictText
        #expect(c(conflict(.name, kept: "Home", other: "Den"), "Home")
            == "‘Home’ was kept for Home. Another device changed the name to ‘Den’.")
        #expect(c(conflict(.kind, kept: "M3U", other: "Xtream"), "Den")
            == "‘M3U’ was kept for Den. Another device changed the type to ‘Xtream’.")
        #expect(c(conflict(.xtreamServer, kept: "a.example.com", other: "b.example.com"), "Den")
            == "‘a.example.com’ was kept for Den. Another device changed the server to ‘b.example.com’.")
        #expect(c(conflict(.xtreamUsername, kept: "me", other: "you"), "Den")
            == "‘me’ was kept for Den. Another device changed the username to ‘you’.")
    }

    @Test func missingSourceNameFallsBack() {
        let text = SyncStatusPresentation.conflictText(conflict(.name, kept: "a", other: "b"), sourceName: nil)
        #expect(text == "‘a’ was kept for this source. Another device changed the name to ‘b’.")
    }

    @Test func buttonTitlesAndValues() {
        #expect(SyncStatusPresentation.useOtherTitle(conflict(.xtreamServer, kept: "a", other: "b.example.com")) == "Use ‘b.example.com’")
        #expect(SyncStatusPresentation.keepTitle == "Keep")
        #expect(SyncStatusPresentation.toggleValue(isOn: true) == "On")
        #expect(SyncStatusPresentation.toggleValue(isOn: false) == "Off")
    }

    /// The row only ever shows the conflict's display strings, so a server host never grows a path or token.
    @Test func serverDisplayIsHostOnly() {
        let url = URL(string: "https://user:pw@panel.example.com:8080/get.php?username=a&password=SECRET")!
        let shown = SyncConflict.displayServer(url)
        #expect(shown == "panel.example.com")
        let text = SyncStatusPresentation.conflictText(conflict(.xtreamServer, kept: shown, other: shown), sourceName: "S")
        #expect(!text.contains("SECRET") && !text.contains("get.php") && !text.contains("pw"))
    }

    @Test func offNoteMentionsCloudCopiesStay() {
        #expect(SyncStatusPresentation.offNote.localizedStandardContains("iCloud"))
    }
}
