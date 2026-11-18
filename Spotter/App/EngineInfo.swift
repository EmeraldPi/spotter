import AetherEngine

/// Build-time facts about the playback engine, surfaced in About (Phase 5).
enum EngineInfo {
    static var aetherEngineVersion: String { AetherEngine.version }
}
