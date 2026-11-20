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

        // Panels are PHP: a raw `+` in the query is a space, `%2B` is a plus. Decode the way `$_GET` does.
        func formDecoded(_ text: Substring) -> String? {
            text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding
        }
        var values: [String: [String]] = [:]
        for pair in (components.percentEncodedQuery ?? "").split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let name = formDecoded(parts[0])?.lowercased(),
                  name == "username" || name == "password", let value = formDecoded(parts[1])
            else { continue }
            values[name, default: []].append(value)
        }
        // Servers disagree on first vs last duplicate, so a repeated key is no suggestion at all.
        guard let usernames = values["username"], usernames.count == 1, !usernames[0].isEmpty,
              let passwords = values["password"], passwords.count == 1, !passwords[0].isEmpty
        else { return nil }
        let username = usernames[0], password = passwords[0]

        // `normalize` drops `get.php` and everything after it, and the query with it.
        guard let server = try? XtreamServer.normalize(trimmed) else { return nil }
        return (server, username, password)
    }
}
