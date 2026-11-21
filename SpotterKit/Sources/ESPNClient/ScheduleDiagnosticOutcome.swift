/// How one ESPN request (or a whole query) ended. Deliberately carries no error, body or address.
public enum ScheduleDiagnosticOutcome: Sendable, Equatable {
    case ok
    case httpStatus(Int)
    case timeout
    case decode
    case network
    /// Task cancellation; never reported as a service timeout.
    case cancelled
}
