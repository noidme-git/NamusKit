/// Where a value sits in a JSON document, as a JSON Pointer (RFC 6901): `/body/children/0/props/title`.
///
/// Every diagnostic carries one, so an editor or a tool can go straight to the value it's about.
public struct JSONPointer: Hashable, Sendable, CustomStringConvertible {
    /// The document itself.
    public static let root = JSONPointer(tokens: [])

    /// The keys and array indexes from the top of the document down to the value, unescaped.
    public let tokens: [String]

    /// The pointer made of `tokens`, unescaped keys and array indexes.
    public init(tokens: [String]) {
        self.tokens = tokens
    }

    /// The pointer to the member `key` of the object this pointer points to.
    public func appending(_ key: String) -> JSONPointer {
        JSONPointer(tokens: tokens + [key])
    }

    /// The pointer to the element at `index` of the array this pointer points to.
    public func appending(_ index: Int) -> JSONPointer {
        JSONPointer(tokens: tokens + [String(index)])
    }

    /// The pointer as RFC 6901 writes it, with `~` and `/` in keys escaped as `~0` and `~1`; empty for the document.
    public var description: String {
        tokens.map { "/" + $0.replacing("~", with: "~0").replacing("/", with: "~1") }.joined()
    }

    /// The pointer with any token that isn't plainly a name or an index replaced by `*`, so a log never carries text
    /// from a document, such as an unknown key someone wrote.
    var loggable: String {
        tokens.map { token in
            let bytes = Array(token.utf8)
            let isPlain = (1...Identifier.maximumLength).contains(bytes.count)
                && bytes.allSatisfy { ASCII.isLetterOrDigit($0) || $0 == 0x24 || $0 == 0x3D }
            return "/" + (isPlain ? token : "*")
        }.joined()
    }
}
