import Foundation
import Testing

@Suite struct PrivacyManifestTests {
    @Test func appManifestDeclaresNoTrackingAndOnlyBootTimeReason() throws {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(plist["NSPrivacyTracking"] as? Bool == false)
        #expect((plist["NSPrivacyTrackingDomains"] as? [Any])?.isEmpty == true)
        #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
        let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        #expect(apis.count == 1)
        #expect(apis.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategorySystemBootTime")
        #expect(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["35F9.1"])
    }

    @Test func engineManifestIsBundled() throws {
        let engine = try #require(Bundle.main.url(forResource: "AetherEngine_AetherEngine", withExtension: "bundle"))
        #expect(FileManager.default.fileExists(atPath: engine.appending(path: "PrivacyInfo.xcprivacy").path(percentEncoded: false)))
    }

    // MARK: iCloud entitlements (Task 10)

    private static let repoRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Every way an entitlements dictionary can differ from the one the sync design allows: exactly the KVS identifier
    /// (explicit team-prefixed id, so iOS and tvOS share ONE store), the one CloudKit container with the CloudKit service
    /// only (no Drive/Documents), and today's default keychain group. Anything extra or different is a violation.
    /// Both targets additionally allow `aps-environment = development` (Xcode maps it to production at
    /// distribution): tvOS App Store validation requires the push entitlement on any app containing icloud-services,
    /// and iOS TestFlight subscription saves are rejected with invalidArguments without it (build 15 proof).
    /// Neither target may carry `production`.
    static func entitlementViolations(_ plist: [String: Any], allowingPush: Bool = false) -> [String] {
        var out: [String] = []
        var want: [String: Any] = [
            "com.apple.developer.ubiquity-kvstore-identifier": "$(TeamIdentifierPrefix)com.emeraldpi.spotter",
            "com.apple.developer.icloud-container-identifiers": ["iCloud.com.emeraldpi.spotter"],
            "com.apple.developer.icloud-services": ["CloudKit"],
            "keychain-access-groups": ["$(AppIdentifierPrefix)com.emeraldpi.spotter"],
        ]
        if allowingPush { want["aps-environment"] = "development" }
        for key in plist.keys.sorted() where want[key] == nil { out.append("unexpected key \(key)") }
        for (key, value) in want.sorted(by: { $0.key < $1.key }) {
            guard let got = plist[key] else { out.append("missing \(key)"); continue }
            if let s = value as? String, got as? String != s { out.append("wrong \(key)") }
            if let a = value as? [String], got as? [String] != a { out.append("wrong \(key)") }
        }
        return out
    }

    private func entitlements(_ path: String) throws -> [String: Any] {
        let url = Self.repoRoot.appending(path: path)
        return try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    }

    @Test func bothAppTargetsPinExactlyTheSyncEntitlements() throws {
        #expect(Self.entitlementViolations(try entitlements("Spotter/Spotter.entitlements"), allowingPush: true) == [])
        #expect(Self.entitlementViolations(try entitlements("SpotterTV/SpotterTV.entitlements"), allowingPush: true) == [])
    }

    @Test func entitlementPinRejectsEveryDeviation() throws {
        let good = try entitlements("Spotter/Spotter.entitlements")
        var cfBundle = good
        cfBundle["com.apple.developer.ubiquity-kvstore-identifier"] = "$(CFBundleIdentifier)"
        #expect(Self.entitlementViolations(cfBundle, allowingPush: true) == ["wrong com.apple.developer.ubiquity-kvstore-identifier"])
        var drive = good
        drive["com.apple.developer.icloud-services"] = ["CloudKit", "CloudDocuments"]
        #expect(Self.entitlementViolations(drive, allowingPush: true) == ["wrong com.apple.developer.icloud-services"])
        var extra = good
        extra["com.apple.developer.ubiquity-container-identifiers"] = ["iCloud.com.emeraldpi.spotter"]
        #expect(Self.entitlementViolations(extra, allowingPush: true) == ["unexpected key com.apple.developer.ubiquity-container-identifiers"])
        var missing = good
        missing["keychain-access-groups"] = nil
        #expect(Self.entitlementViolations(missing, allowingPush: true) == ["missing keychain-access-groups"])
        var iosWrongPush = good
        iosWrongPush["aps-environment"] = "production"
        #expect(Self.entitlementViolations(iosWrongPush, allowingPush: true) == ["wrong aps-environment"])
        var tvWrongPush = good
        tvWrongPush["aps-environment"] = "production"
        #expect(
            Self.entitlementViolations(tvWrongPush, allowingPush: true) == ["wrong aps-environment"])
    }

    @Test func manifestStillDeclaresNoCollectedDataAfterSync() throws {
        // KVS and CloudKit are not required-reason APIs, so the manifest content must be unchanged by sync:
        // the only accessed API stays SystemBootTime 35F9.1 (see appManifestDeclaresNoTrackingAndOnlyBootTimeReason).
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        #expect(Set(plist.keys) == ["NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes", "NSPrivacyAccessedAPITypes"])
    }
}
