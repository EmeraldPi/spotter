/// Accepts a JSON string, integer or floating-point number and exposes it as text. Anything else yields `nil`.
struct FlexibleString: Decodable {
    let value: String?

    init(from decoder: any Decoder) throws {
        guard let container = try? decoder.singleValueContainer() else {
            value = nil
            return
        }
        if let string = try? container.decode(String.self) {
            value = string
        } else if let int = try? container.decode(Int.self) {
            value = String(int)
        } else if let double = try? container.decode(Double.self) {
            if let exact = Int(exactly: double) {
                value = String(exact)
            } else {
                value = double.isFinite ? String(double) : nil
            }
        } else {
            value = nil
        }
    }
}
