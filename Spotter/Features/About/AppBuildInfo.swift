import Foundation
import SpotterAbout

enum AppBuildInfo {
    /// "1.0 (1)", the short version alone, or "Unknown". Wrong-typed or empty metadata is ignored.
    static func versionText(info: [String: Any]) -> String {
        let version = (info["CFBundleShortVersionString"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let build = (info["CFBundleVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard let version else { return "Unknown" }
        guard let build else { return version }
        return "\(version) (\(build))"
    }
}
