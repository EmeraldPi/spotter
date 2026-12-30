/// Splits a long stream list into the rows worth showing first and the rest, which stays behind one "show more" row.
/// A network such as CBS matches every affiliate the user has, and most of those show a different game.
public struct StreamShortlist: Sendable, Hashable {
    /// Lists up to this long are shown whole; also how many rows show when no stream is confirmed.
    public static let limit = 8

    public let visible: [StreamMatch]
    public let others: [StreamMatch]
    /// True when `visible` holds the confirmed streams, false when it is only the start of an unconfirmed list.
    public let isConfirmed: Bool

    public init(_ matches: [StreamMatch]) {
        let confirmed = matches.filter(\.isConfirmed)
        isConfirmed = !confirmed.isEmpty
        if matches.count <= Self.limit {
            visible = matches
            others = []
        } else if confirmed.isEmpty {
            visible = Array(matches.prefix(Self.limit))
            others = Array(matches.dropFirst(Self.limit))
        } else {
            visible = confirmed
            others = matches.filter { !$0.isConfirmed }
        }
    }
}
