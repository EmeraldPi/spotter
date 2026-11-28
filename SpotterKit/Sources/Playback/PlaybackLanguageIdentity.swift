import Foundation

/// Folds a BCP-47 tag to one comparable identity: the lowercased alpha-2 primary subtag (`eng` and `en-US` agree),
/// or the lowercased primary subtag when it has no two-letter form.
enum PlaybackLanguageIdentity {
    static func folded(_ tag: String) -> String? {
        guard let primary = tag.split(separator: "-").first?.lowercased(), !primary.isEmpty else { return nil }
        return Locale.LanguageCode(primary).identifier(.alpha2) ?? primary
    }

    static func equal(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs, let a = folded(lhs), let b = folded(rhs) else { return false }
        return a == b
    }
}
