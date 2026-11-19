import CryptoKit
import Foundation

public enum EncryptedFileStoreError: Error, Equatable, Sendable {
    /// The file exists but couldn't be decrypted or decoded (wrong key or corruption).
    case unreadable
}

/// Persists one Codable value as AES-GCM–sealed JSON.
public actor EncryptedFileStore<Value: Codable & Sendable> {
    private let fileURL: URL
    private let keyProvider: @Sendable () async throws -> SymmetricKey

    public init(fileURL: URL, keyProvider: @escaping @Sendable () async throws -> SymmetricKey) {
        self.fileURL = fileURL
        self.keyProvider = keyProvider
    }

    public func load() async throws -> Value? {
        let sealed: Data
        do {
            sealed = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
        let key = try await keyProvider()
        do {
            let box = try AES.GCM.SealedBox(combined: sealed)
            let plain = try AES.GCM.open(box, using: key)
            return try Self.makeDecoder().decode(Value.self, from: plain)
        } catch {
            throw EncryptedFileStoreError.unreadable
        }
    }

    public func save(_ value: Value) async throws {
        let key = try await keyProvider()
        let plain = try Self.makeEncoder().encode(value)
        guard let combined = try AES.GCM.seal(plain, using: key).combined else {
            throw EncryptedFileStoreError.unreadable
        }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS) || os(tvOS)
        try combined.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try combined.write(to: fileURL, options: .atomic)
        #endif
    }

    public func delete() async throws {
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(string) { return date }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid ISO8601 date: \(string)"))
        }
        return decoder
    }
}
