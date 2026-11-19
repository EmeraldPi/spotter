import Foundation

/// DEBUG-only: `-SpotterOpenSourceEditor add` opens the add-source sheet when the Sources tab appears.
enum InitialSourceEditorArgument {
    static var route: SourceEditorRoute? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterOpenSourceEditor"), index + 1 < args.count else { return nil }
        return args[index + 1] == "add" ? .add : nil
        #else
        return nil
        #endif
    }
}
