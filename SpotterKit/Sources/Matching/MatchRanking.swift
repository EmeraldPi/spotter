import SpotterModels

public enum MatchRanking {
    /// True when `a` ranks ahead of `b`: pinned, confirmed, score ↓, quality ↓, non-backup, source order ↑, name ↑, id ↑.
    public static func ranksAhead(_ a: StreamMatch, _ b: StreamMatch) -> Bool {
        if a.isPinned != b.isPinned { return a.isPinned }
        if a.isConfirmed != b.isConfirmed { return a.isConfirmed }
        if a.score != b.score { return a.score > b.score }
        if a.channel.quality != b.channel.quality { return a.channel.quality > b.channel.quality }
        if a.channel.isBackup != b.channel.isBackup { return !a.channel.isBackup }
        if a.sourceOrder != b.sourceOrder { return a.sourceOrder < b.sourceOrder }
        if a.channel.name != b.channel.name { return a.channel.name < b.channel.name }
        return a.id.rawValue < b.id.rawValue
    }
}
