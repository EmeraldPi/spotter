import SpotterModels

/// Raw, user-entered source fields (strings, unvalidated) as edited in the source form.
struct SourceDraft: Equatable {
    var name: String = ""
    var kind: SourceKind = .m3u
    var m3uURL: String = ""
    var xtreamServer: String = ""
    var xtreamUsername: String = ""
    var xtreamPassword: String = ""
    var guideOverride: String = ""
}
