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
}
