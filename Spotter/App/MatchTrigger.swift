/// What the matching driver reacts to; any change restarts its task.
struct MatchTrigger: Hashable {
    let ready: Bool
    let gamesSignature: Int
    let contentRevision: Int
    let overridesRevision: Int
}
