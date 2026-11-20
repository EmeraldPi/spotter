import Foundation
import SpotterModels

public enum XtreamServer {
    private static let apiFiles: Set<String> = ["player_api.php", "get.php", "xmltv.php"]

    /// Cleans a user-entered address into a base URL: scheme, host, port and base path only.
    public static func normalize(_ input: String) throws -> URL {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SourceProblem.invalidAddress }
        if !text.contains("://") { text = "http://" + text }
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(), !host.isEmpty
        else { throw SourceProblem.invalidAddress }

        var segments: [Substring] = []
        for segment in components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: true) {
            if apiFiles.contains(segment.lowercased()) { break }
            segments.append(segment)
        }
        var result = "\(scheme)://\(host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host)"
        if let port = components.port { result += ":\(port)" }
        if !segments.isEmpty { result += "/" + segments.joined(separator: "/") }
        guard let url = URL(string: result) else { throw SourceProblem.invalidAddress }
        return url
    }
}
