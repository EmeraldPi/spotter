import Foundation
import SpotterModels
import SpotterNetworking

public struct XtreamClient: Sendable {
    private let loader: any HTTPDataLoading

    public init(loader: any HTTPDataLoading) {
        self.loader = loader
    }

    @concurrent
    public func authenticate(_ credentials: XtreamCredentials) async throws -> XtreamAccount {
        let data = try await fetch(Self.apiURL(credentials, action: nil))
        guard let response = try? JSONDecoder().decode(XtreamUserInfoDTO.Response.self, from: data) else {
            throw Self.nonJSONProblem(data)
        }
        // Valid JSON without a user_info object isn't an Xtream panel answer.
        guard let info = response.userInfo else { throw SourceProblem.unreachable }
        guard info.auth?.intValue == 1 else { throw SourceProblem.unauthorized }

        // Non-positive or absurd (beyond year 9999) values mean "no expiry".
        let expiry = info.expDate?.value.flatMap(Double.init).flatMap {
            $0 > 0 && $0 <= Self.maxExpiry ? Date(timeIntervalSince1970: $0) : nil
        }
        let status = info.status?.value?.lowercased()
        if status == "expired" || (expiry.map { $0 < Date() } ?? false) {
            throw SourceProblem.accountExpired(expiry)
        }
        if status == "banned" || status == "disabled" { throw SourceProblem.accountDisabled }

        return XtreamAccount(
            expiresAt: expiry,
            maxConnections: info.maxConnections?.intValue,
            activeConnections: info.activeCons?.intValue,
            allowedFormats: (info.allowedOutputFormats ?? []).compactMap { $0.value?.lowercased() }
        )
    }

    @concurrent
    public func liveChannels(_ credentials: XtreamCredentials, sourceID: SourceID, account: XtreamAccount) async throws -> [Channel] {
        var groups: [String: String] = [:]
        do {
            let data = try await fetch(Self.apiURL(credentials, action: "get_live_categories"))
            if let categories = try? JSONDecoder().decode([XtreamCategoryDTO].self, from: data) {
                for category in categories {
                    if let id = category.categoryID?.value, let name = category.categoryName?.value { groups[id] = name }
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Categories are optional: channels simply have no groups.
        }
        try Task.checkCancellation()

        let data = try await fetch(Self.apiURL(credentials, action: "get_live_streams"))
        guard let streams = try? JSONDecoder().decode([XtreamLiveStreamDTO].self, from: data) else {
            throw Self.nonJSONProblem(data)
        }
        let ext = account.allowedFormats.isEmpty || account.allowedFormats.contains("ts") ? "ts" : "m3u8"
        let base = credentials.server.absoluteString
        let user = Self.encodeSegment(credentials.username)
        let pass = Self.encodeSegment(credentials.password)

        var channels: [Channel] = []
        for stream in streams {
            guard let streamID = stream.streamID?.intValue, streamID > 0,
                  let name = stream.name?.value, !SectionHeaderFilter.isSectionHeader(name)
            else { continue }
            if let type = stream.streamType?.value?.lowercased(), type != "live", type != "created_live" { continue }
            guard let url = URL(string: "\(base)/live/\(user)/\(pass)/\(streamID).\(ext)") else { continue }
            channels.append(Channel(
                id: ChannelID(sourceID: sourceID, key: String(streamID)),
                sourceID: sourceID,
                name: name,
                normalizedName: ChannelNameNormalizer.normalize(name),
                tvgID: stream.epgChannelID?.value,
                logoURL: stream.streamIcon?.value.flatMap(Self.validURL),
                group: stream.categoryID?.value.flatMap { groups[$0] },
                number: stream.num?.intValue,
                quality: ChannelNameNormalizer.quality(of: name),
                isBackup: ChannelNameNormalizer.isBackup(name),
                streamURL: url
            ))
        }
        return channels
    }

    public static func guideURL(_ credentials: XtreamCredentials) -> URL {
        var components = URLComponents(url: credentials.server, resolvingAgainstBaseURL: false)!
        components.percentEncodedPath += "/xmltv.php"
        components.percentEncodedQuery = query(credentials, action: nil)
        return components.url!
    }

    // MARK: - Helpers

    private func fetch(_ url: URL) async throws -> Data {
        do {
            let (data, response) = try await loader.data(for: .spotter(url, timeout: 20))
            guard (200..<300).contains(response.statusCode) else { throw SourceProblem.unreachable }
            return data
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            // Never forward the underlying error: it can embed the request URL (and so the password).
            throw SourceProblem.unreachable
        }
    }

    /// A 2xx short plain-text body is how panels at their connection cap answer.
    /// Valid JSON of the wrong shape is never a connection-limit answer.
    private static func nonJSONProblem(_ data: Data) -> SourceProblem {
        let isJSON = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) != nil
        let isShortText = data.count <= 512 && !data.isEmpty && String(data: data, encoding: .utf8) != nil
        return !isJSON && isShortText ? .connectionLimit : .unreachable
    }

    private static let maxExpiry: Double = 253_402_300_799

    private static func apiURL(_ credentials: XtreamCredentials, action: String?) -> URL {
        var components = URLComponents(url: credentials.server, resolvingAgainstBaseURL: false)!
        components.percentEncodedPath += "/player_api.php"
        components.percentEncodedQuery = query(credentials, action: action)
        return components.url!
    }

    private static func query(_ credentials: XtreamCredentials, action: String?) -> String {
        var query = "username=\(encodeSegment(credentials.username))&password=\(encodeSegment(credentials.password))"
        if let action { query += "&action=\(action)" }
        return query
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encodeSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    private static func validURL(_ string: String) -> URL? {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }
}
