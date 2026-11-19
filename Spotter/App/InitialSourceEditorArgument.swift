import Foundation
import SpotterModels

/// DEBUG-only: `-SpotterOpenSourceEditor <add|xtream>` opens the add-source sheet (Xtream preselected for `xtream`) when the Sources tab appears.
enum InitialSourceEditorArgument {
    static var route: SourceEditorRoute? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterOpenSourceEditor"), index + 1 < args.count else { return nil }
        return ["add", "xtream"].contains(args[index + 1]) ? .add : nil
        #else
        return nil
        #endif
    }

    /// Kind preselected in the add sheet (DEBUG launch argument only).
    static var kind: SourceKind {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("xtream") ? .xtream : .m3u
        #else
        .m3u
        #endif
    }
}
