import Foundation

/// The wire wrapper for one key's document.
public struct SyncEnvelope<Body: Codable & Sendable>: Codable, Sendable {
    public var schema: Int
    public var writer: DeviceID
    public var body: Body

    public init(schema: Int = SyncSchema.current, writer: DeviceID, body: Body) {
        self.schema = schema
        self.writer = writer
        self.body = body
    }

    private struct Header: Decodable { var schema: Int }

    /// Classifies stored bytes. A `schema` above `SyncSchema.current` is `.newerSchema`: the caller must
    /// treat that key as read-only (never overwrite it) and report it, even if the body would not decode.
    public static func read(_ data: Data) -> SyncEnvelopeReadResult<Body> {
        guard let header = try? SyncCoding.decode(Header.self, from: data) else { return .malformed }
        if header.schema > SyncSchema.current { return .newerSchema(header.schema) }
        guard let envelope = try? SyncCoding.decode(SyncEnvelope<Body>.self, from: data) else {
            return .malformed
        }
        return .readable(envelope)
    }
}

extension SyncEnvelope: Equatable where Body: Equatable {}
