/// Decodes an array, silently skipping elements that fail to decode. A non-array value yields an empty list.
struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: any Decoder) throws {
        guard var container = try? decoder.unkeyedContainer() else {
            elements = []
            return
        }
        var result: [Element] = []
        while !container.isAtEnd {
            // Attempt never throws, so the container always advances exactly one element.
            if let attempt = try? container.decode(Attempt.self), let value = attempt.value {
                result.append(value)
            }
        }
        elements = result
    }

    private struct Attempt: Decodable {
        let value: Element?

        init(from decoder: any Decoder) throws {
            value = try? Element(from: decoder)
        }
    }
}
