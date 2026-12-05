import CloudSync
import Foundation

/// Pure copy for the iCloud sync Settings section, shared with tvOS (no UIKit, no platform conditionals).
///
/// OWNER COPY REVIEW: every string in this file is new, unreviewed copy.
enum SyncStatusPresentation {
    static let toggleTitle = "Sync with iCloud"
    static let keepTitle = "Keep"
    /// D2: turning sync off never removes what already reached iCloud. Shown beside the "off" footer.
    static let offNote = "Turning sync off keeps your data on this device and leaves copies already in iCloud in place."

    static func footer(availability: SyncAvailability, locale: Locale = .current) -> String {
        switch availability {
        case .disabled: "Off on this device."
        case .unavailable: "iCloud isn't available. Changes are saved on this device and sync when iCloud is back."
        case .syncing: "Syncing…"
        case .upToDate(let date):
            "Up to date · " + date.formatted(Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide).locale(locale))
        case .problem(.quotaExceeded): "iCloud storage for Spotter is full. Sync is paused."
        case .problem(.newerSchema):
            "A newer Spotter version synced data this version can't read. Update Spotter on this device."
        }
    }

    static func toggleValue(isOn: Bool) -> String { isOn ? "On" : "Off" }

    static func fieldName(_ field: SyncConflictField) -> String {
        switch field {
        case .name: "name"
        case .kind: "type"
        case .xtreamServer: "server"
        case .xtreamUsername: "username"
        }
    }

    /// `kept` and `other` are the conflict's own display strings (a server is already host-only there).
    static func conflictText(_ conflict: SyncConflict, sourceName: String?) -> String {
        let source = sourceName.flatMap { $0.isEmpty ? nil : $0 } ?? "this source"
        return "‘\(conflict.kept)’ was kept for \(source). Another device changed the \(fieldName(conflict.field)) to ‘\(conflict.other)’."
    }

    static func useOtherTitle(_ conflict: SyncConflict) -> String { "Use ‘\(conflict.other)’" }
}
