/// The first element of `stream` that meets `condition`, or nil if the stream ends first.
func first<Element: Sendable>(
    in stream: AsyncStream<Element>,
    where condition: (Element) -> Bool
) async -> Element? {
    for await element in stream where condition(element) {
        return element
    }
    return nil
}

/// The next `count` elements of `stream`, fewer if it ends first.
func prefix<Element: Sendable>(_ count: Int, of stream: AsyncStream<Element>) async -> [Element] {
    var elements: [Element] = []
    for await element in stream {
        elements.append(element)
        if elements.count == count { break }
    }
    return elements
}
