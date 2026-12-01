import Foundation

public enum SyncSchema {
    /// The schema this build writes. A key written with a greater schema is read-only here.
    public static let current = 1
}
