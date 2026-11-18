public enum ESPNError: Error, Equatable {
    case badResponse
    case http(status: Int)
}
