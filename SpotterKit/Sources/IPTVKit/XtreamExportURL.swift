import Foundation

/// Recognises the M3U export address an Xtream panel hands out (`…/get.php?username=…&password=…`).
public enum XtreamExportURL {
    /// The server, username and password inside an Xtream export address, or `nil` when `text` isn't one.
    /// The password is a secret: callers must not log it.
    public static func credentials(in text: String) -> (server: URL, username: String, password: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let last = components.path.split(separator: "/").last,
              last.lowercased() == "get.php"
        else { return nil }

        func value(_ name: String) -> String? {
            let found = components.queryItems?.first { $0.name.lowercased() == name }?.value
            guard let found, !found.isEmpty else { return nil }
            return found
        }
        guard let username = value("username"), let password = value("password") else { return nil }

        // `normalize` drops `get.php` and everything after it, and the query with it.
        guard let server = try? XtreamServer.normalize(trimmed) else { return nil }
        return (server, username, password)
    }
}
