import Foundation
import SpotterModels

/// The wire boundary for source metadata: maps a local `Source` to its `SourceSyncRecord`. The field rules live
/// in `SourceSyncRecord` itself (its initializers and decoder validate), so no record can exist unvalidated.
///
/// The server travels as its ORIGIN ONLY: scheme, host and port. There is deliberately no slot for a path,
/// query, fragment or userinfo, so nothing credential-bearing can reach KVS whatever the local URL looks like
/// (the full local URL is untouched locally). Every source projects; problem fields are handled field-scoped:
/// - a non-http(s) or hostless server becomes `nil`;
/// - an email- or URL-shaped username is left off (`nil`); peers wait for the credential transport under the
///   Task 4/7 binding gate;
/// - a URL-shaped name becomes `""`.
///
/// POINTER for the engine (Task 6/7): subpath providers, the full server URL, email usernames and M3U/guide
/// URLs ride the CloudKit credential payload (Task 7). The engine diffs local sources against this document
/// to find them, and must never let a document-projected `Source` (origin-only server, maybe no username, maybe
/// an empty name) overwrite a richer local value.
public enum SourceSyncProjection {
    /// The per-record JSON keys. Document/register/stamp structure keys are pinned by tests separately.
    public static let allowedKeys: Set<String> = [
        "id", "addedAt", "name", "kind", "xtreamServer", "xtreamUsername", "hasGuideOverride", "isEnabled",
    ]

    /// The record for `source`, every field written at `stamp`. Never fails: no source is skipped whole.
    public static func record(from source: Source, stamp: SyncStamp) -> SourceSyncRecord {
        SourceSyncRecord(projecting: source, stamp: stamp)
    }
}
