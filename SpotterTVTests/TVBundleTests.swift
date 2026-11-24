import Foundation
import SpotterAbout
import Testing
@testable import SpotterTV

@Suite struct TVBundleTests {
    @Test func allowsPlainHTTPForUserSources() throws {
        let ats = try #require(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any])
        #expect(ats["NSAllowsArbitraryLoads"] as? Bool == true)
    }

    @Test func identityIsTheAppleTVApp() {
        #expect(Bundle.main.bundleIdentifier == "com.emeraldpi.spotter")
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Spotter")
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIDeviceFamily") as? [Int] == [3])
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") as? String == "Automatic")
    }

    @Test func linkedEngineIsThePinnedDisclosure() {
        #expect(EngineInfo.aetherEngineVersion == "7.70.0")
        #expect(EngineInfo.aetherEngineVersion == AboutCatalog.aetherEngineVersion)
    }

    @Test(arguments: LicenseResource.allCases)
    func everyBundledLicenseLoads(_ resource: LicenseResource) async throws {
        #expect(try await !LicenseBundle.text(for: resource).isEmpty)
    }

    @Test func debugHostBundlesThePreviewFixtures() {
        #expect(Bundle.main.url(forResource: "header-nba", withExtension: "json") != nil)
    }
}
