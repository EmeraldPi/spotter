public enum HTTPError: Error, Equatable {
    case notHTTP
    case status(Int)
}
