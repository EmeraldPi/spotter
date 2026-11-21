import Foundation

public struct OpenSourceDisclosure: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let license: String
    public let version: String?
    public let sourceURL: URL
    public let additionalSourceURLs: [URL]
    public let notices: [String]
    public let licenses: [LicenseResource]

    public init(
        id: String, title: String, license: String, version: String?, sourceURL: URL,
        additionalSourceURLs: [URL] = [], notices: [String] = [], licenses: [LicenseResource]
    ) {
        self.id = id
        self.title = title
        self.license = license
        self.version = version
        self.sourceURL = sourceURL
        self.additionalSourceURLs = additionalSourceURLs
        self.notices = notices
        self.licenses = licenses
    }
}
