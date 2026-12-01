import Foundation
import Storage
import Testing

/// The JSON stores must avoid Library/Application Support on tvOS: the OS refuses to create it there
/// (mkdir fails 513 on device, so no source, preference or override ever persists). Pins the relocation:
/// one shared base, never Application Support. iOS is unaffected (this file compiles only for tvOS).
#if os(tvOS)
@Suite struct TVStorageLocationTests {
    @Test func jsonStoresAvoidApplicationSupport() {
        let files = [
            StorageLocation.preferencesFile, StorageLocation.sourcesFile, StorageLocation.matchOverridesFile,
        ]
        for file in files {
            #expect(!file.path(percentEncoded: false).contains("Application Support"))
        }
    }

    @Test func jsonStoresShareOneBaseDirectory() {
        let dirs = Set([
            StorageLocation.preferencesFile.deletingLastPathComponent(),
            StorageLocation.sourcesFile.deletingLastPathComponent(),
            StorageLocation.matchOverridesFile.deletingLastPathComponent(),
        ])
        #expect(dirs.count == 1)
    }
}
#endif
