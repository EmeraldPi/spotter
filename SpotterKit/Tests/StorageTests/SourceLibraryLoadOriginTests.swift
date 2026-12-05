import Foundation
import SpotterModels
import Testing
@testable import Storage

@Suite struct SourceLibraryLoadOriginTests {
    private actor MemoryFile: SourcesFileStoring {
        var data: Data?
        init(_ data: Data? = nil) { self.data = data }
        func loadData() async throws -> Data? { data }
        func saveData(_ data: Data) async throws { self.data = data }
    }

    private func library(_ file: MemoryFile) -> SourceLibrary {
        SourceLibrary(
            secrets: InMemorySecretStore(), sourcesFileStore: file, quarantineURL: nil,
            cacheRoot: { URL.temporaryDirectory.appending(path: $0.rawValue.uuidString) })
    }

    @Test func absentFileLoadsAsMissing() async throws {
        let loaded = try await library(MemoryFile()).load()
        #expect(loaded.origin == .missing)
        #expect(loaded.sources.isEmpty)
    }

    @Test func savedFileLoadsAsFileEvenWhenEmpty() async throws {
        let file = MemoryFile()
        let lib = library(file)
        try await lib.save(sources: [], statuses: [:], pendingDeletions: [])
        #expect(try await lib.load().origin == .file)
    }

    @Test func unreadableFileStillThrows() async throws {
        let file = MemoryFile(Data("not json".utf8))
        await #expect(throws: (any Error).self) { try await library(file).load() }
    }
}
