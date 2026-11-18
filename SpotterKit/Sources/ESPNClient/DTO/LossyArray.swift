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
            if let element = try? container.decode(Element.self) {
                result.append(element)
            } else {
                _ = try? container.decode(Discard.self)
            }
        }
        elements = result
    }

    private struct Discard: Decodable {
        init(from decoder: any Decoder) throws {}
    }
}
