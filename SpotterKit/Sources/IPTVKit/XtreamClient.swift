import Foundation
import SpotterModels
import SpotterNetworking

public struct XtreamClient: Sendable {
    private let loader: any HTTPDataLoading
    private let retryDelay: Duration
    private let progressInterval: Duration

    /// `retryDelay`: wait before the single retry of a throttled reply. Progress updates are limited to one per 100 ms.
    public init(loader: any HTTPDataLoading, retryDelay: Duration = .seconds(2)) {
        self.init(loader: loader, retryDelay: retryDelay, progressInterval: .milliseconds(100))
    }

    /// Test seam: `progressInterval` is not public.
    init(loader: any HTTPDataLoading, retryDelay: Duration, progressInterval: Duration) {
        self.loader = loader
        self.retryDelay = retryDelay
        self.progressInterval = progressInterval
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

    /// - Parameter progress: Called on the loading task between reads; must return quickly (hand the value off,
    ///   don't do work) — a slow callback slows the download.
    @concurrent
    public func liveChannels(
        _ credentials: XtreamCredentials, sourceID: SourceID, account: XtreamAccount,
        progress: (@Sendable (LoadProgress) -> Void)? = nil
    ) async throws -> [Channel] {
        let startedAt = ContinuousClock.now
        var groups: [String: String] = [:]
        do {
            let categoriesURL = Self.apiURL(credentials, action: "get_live_categories")
            // Fetch errors (transport, non-2xx) propagate to the catch below: no retry. Only a 2xx reply that
            // isn't a list (the throttle case) waits and asks once more. Categories stay optional either way.
            let first = try await fetch(categoriesURL)
            var categories = try? JSONDecoder().decode([XtreamCategoryDTO].self, from: first)
            if categories == nil {
                try await Task.sleep(for: retryDelay)
                let second = try await fetch(categoriesURL)
                categories = try? JSONDecoder().decode([XtreamCategoryDTO].self, from: second)
            }
            for category in categories ?? [] {
                if let id = category.categoryID?.value, let name = category.categoryName?.value { groups[id] = name }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Categories are optional: channels simply have no groups.
        }
        try Task.checkCancellation()

        let streamsURL = Self.apiURL(credentials, action: "get_live_streams")
        var throttle = ProgressThrottle(minimumInterval: progressInterval)
        var attempt = try await fetchStreams(streamsURL, startedAt: startedAt, throttle: &throttle, progress: progress)
        var decoded = try? JSONDecoder().decode([XtreamLiveStreamDTO].self, from: attempt.data)
        if decoded == nil {
            attempt.stream.cancel()  // abandoned reply: stop its transfer before waiting
            try await Task.sleep(for: retryDelay)
            attempt = try await fetchStreams(streamsURL, startedAt: startedAt, throttle: &throttle, progress: progress)
            decoded = try? JSONDecoder().decode([XtreamLiveStreamDTO].self, from: attempt.data)
        }
        guard let streams = decoded else {
            attempt.stream.cancel()
            throw Self.nonJSONProblem(attempt.data)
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
        // The number only ever goes down from what was streamed (filtering), never up.
        progress?(LoadProgress(
            phase: .downloading, kind: .xtream, channels: min(channels.count, attempt.objects),
            bytesReceived: attempt.bytesReceived, bytesExpected: attempt.bytesExpected, startedAt: startedAt
        ))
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

    private struct StreamsReply {
        var stream: HTTPByteStream
        var data: Data
        var objects: Int
        var bytesReceived: Int64
        var bytesExpected: Int64?
    }

    /// Streams `get_live_streams`, counting objects as the bytes arrive. The first update of every attempt
    /// (on its first body chunk) is forced, so a retry resets the displayed count.
    private func fetchStreams(
        _ url: URL, startedAt: ContinuousClock.Instant, throttle: inout ProgressThrottle,
        progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> StreamsReply {
        let stream: HTTPByteStream
        let response: HTTPURLResponse
        do {
            (stream, response) = try await loader.bytes(for: .spotter(url, timeout: 20))
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw SourceProblem.unreachable
        }
        guard (200..<300).contains(response.statusCode) else {
            stream.cancel()
            throw SourceProblem.unreachable
        }
        let expected = LoadProgress.expectedBytes(of: response)
        func report(_ objects: Int, _ received: Int64, force: Bool) {
            guard let progress, throttle.shouldEmit(at: .now, force: force) else { return }
            progress(LoadProgress(phase: .downloading, kind: .xtream, channels: objects, bytesReceived: received, bytesExpected: expected, startedAt: startedAt))
        }
        var counter = XtreamJSONCounter()
        var data = Data()
        // Headers alone don't end "connecting": a stalled body keeps the waiting state. The first chunk of every
        // attempt is forced, which also resets a retry's displayed count.
        var isFirstChunk = true
        do {
            for try await chunk in stream {
                try Task.checkCancellation()
                data.append(chunk)
                counter.feed(chunk)
                report(counter.objects, Int64(data.count), force: isFirstChunk)
                isFirstChunk = false
            }
        } catch {
            stream.cancel()
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw SourceProblem.unreachable
        }
        return StreamsReply(stream: stream, data: data, objects: counter.objects, bytesReceived: Int64(data.count), bytesExpected: expected)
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
