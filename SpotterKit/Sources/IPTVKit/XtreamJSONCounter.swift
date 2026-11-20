import Foundation

/// Counts the objects directly inside a top-level JSON array as the bytes stream in, without decoding.
/// Counts only when the first non-whitespace byte (after an optional UTF-8 BOM) is `[`; a top-level object
/// (a throttled `{"user_info":…}` reply) stays at 0. String- and escape-aware; chunk boundaries may fall anywhere.
public struct XtreamJSONCounter: Sendable {
    public private(set) var objects = 0

    private enum Mode { case start, array, ignored }
    private var mode = Mode.start
    private var bomIndex = 0
    private var depth = 0
    private var inString = false
    private var escaped = false

    private static let bom: [UInt8] = [0xEF, 0xBB, 0xBF]

    public init() {}

    public mutating func feed(_ chunk: Data) {
        if mode == .ignored { return }
        chunk.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                switch mode {
                case .ignored:
                    return
                case .start:
                    if bomIndex < 3, byte == Self.bom[bomIndex] { bomIndex += 1; continue }
                    bomIndex = 3
                    if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { continue }
                    if byte == UInt8(ascii: "[") { mode = .array; depth = 1 } else { mode = .ignored; return }
                case .array:
                    if inString {
                        if escaped { escaped = false } else if byte == UInt8(ascii: "\\") { escaped = true } else if byte == UInt8(ascii: "\"") { inString = false }
                        continue
                    }
                    switch byte {
                    case UInt8(ascii: "\""): inString = true
                    case UInt8(ascii: "{"):
                        if depth == 1 { objects += 1 }
                        depth += 1
                    case UInt8(ascii: "["): depth += 1
                    case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
                    default: break
                    }
                }
            }
        }
    }
}
