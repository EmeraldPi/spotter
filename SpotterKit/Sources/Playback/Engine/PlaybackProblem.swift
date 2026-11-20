/// Why playback failed, in a form that is safe to show and never carries a URL, header or raw error text.
public enum PlaybackProblem: Error, Sendable, Equatable {
    /// Transient: the only kind bounded recovery may retry automatically.
    case unavailable
    case sourceUnavailable
    case connectionLimit
    case rateLimited
    case refused
    case certificateRejected
    case unsupported
    case storage
    case audioSession
    case recoveryExhausted

    public var message: String {
        switch self {
        case .unavailable: "This stream is temporarily unavailable."
        case .sourceUnavailable: "This stream is no longer available from an enabled source."
        case .connectionLimit:
            "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry."
        case .rateLimited: "The provider is limiting requests. Wait before retrying."
        case .refused: "The provider refused this stream. Check your source or try another stream."
        case .certificateRejected: "The server's certificate couldn't be verified."
        case .unsupported: "This stream couldn't be played in Spotter."
        case .storage: "There isn't enough storage to play this stream. Free some space, then retry."
        case .audioSession: "Audio couldn't be started. Try again."
        case .recoveryExhausted: "Couldn't reconnect to this stream."
        }
    }

    public var isAutomaticallyRecoverable: Bool { self == .unavailable }

    /// Classifies an engine failure on its stable `kind` token and status code, never on message text.
    /// Unknown or missing kinds are terminal (`.unsupported`), not transient.
    static func fromEngine(kindRawValue: String?, underlyingCode: Int?) -> PlaybackProblem {
        switch kindRawValue {
        case "sourceRateLimited":
            return underlyingCode == 509 ? .connectionLimit : .rateLimited
        case "sourceRefused":
            switch underlyingCode {
            case 429, 503: return .rateLimited
            case 509: return .connectionLimit
            case let code? where (500...599).contains(code): return .unavailable
            default: return .refused
            }
        case "liveSourceUnavailable", "reloadFailed", "liveReloadNeverReady":
            return .unavailable
        case "audioSessionFailed":
            return .audioSession
        case "storageExhausted":
            return .storage
        case "sourceCertificateRejected":
            return .certificateRejected
        default:
            // Every other documented kind (open/probe/HLS/Dolby Vision/native item/pipeline/track/range failures)
            // and any unknown or absent kind: terminal, with no decoder or second-player fallback.
            return .unsupported
        }
    }
}
