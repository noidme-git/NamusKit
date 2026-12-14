extension Diagnostic {
    /// Whether this diagnostic comes before `other` in a list (spec 7.4): by file, in code point order of the path;
    /// then by location; then by the code's number; then by message, in code point order.
    ///
    /// Locations: a whole file first, then pointers in document order, then spans by their start. In document order
    /// the reference tokens compare from the left, array indexes as numbers and member names in code point order,
    /// and a pointer that is a prefix of another comes first, so `/children/2` comes before `/children/10`.
    package func precedes(_ other: Diagnostic) -> Bool {
        if file != other.file { return Self.precedesInCodePointOrder(file, other.file) }
        let byLocation = Self.order(location, other.location)
        if byLocation != 0 { return byLocation < 0 }
        if code.number != other.code.number { return code.number < other.code.number }
        return Self.precedesInCodePointOrder(message, other.message)
    }

    /// Whether `lhs` comes before `rhs` by their Unicode scalars' values.
    package static func precedesInCodePointOrder(_ lhs: String, _ rhs: String) -> Bool {
        lhs.unicodeScalars.lexicographicallyPrecedes(rhs.unicodeScalars)
    }

    /// The order of two locations: negative when `lhs` comes first, 0 when they tie, positive when `rhs` does.
    static func order(_ lhs: Location?, _ rhs: Location?) -> Int {
        switch (lhs, rhs) {
        case (nil, nil): 0
        case (nil, _): -1
        case (_, nil): 1
        case (.pointer(let lhs)?, .pointer(let rhs)?): order(pointer: lhs, rhs)
        case (.pointer?, .span?): -1
        case (.span?, .pointer?): 1
        case (.span(let lhs)?, .span(let rhs)?): lhs.start - rhs.start
        }
    }

    /// The document order of two JSON Pointers.
    private static func order(pointer lhs: String, _ rhs: String) -> Int {
        let left = referenceTokens(lhs)
        let right = referenceTokens(rhs)
        for (leftToken, rightToken) in zip(left, right) where leftToken != rightToken {
            if isArrayIndex(leftToken), isArrayIndex(rightToken) {
                return leftToken.count != rightToken.count
                    ? leftToken.count - rightToken.count
                    : (leftToken < rightToken ? -1 : 1)
            }
            return precedesInCodePointOrder(leftToken, rightToken) ? -1 : 1
        }
        return left.count - right.count
    }

    /// A pointer's reference tokens, with `~1` read as `/` and `~0` as `~` (RFC 6901).
    private static func referenceTokens(_ pointer: String) -> [String] {
        guard !pointer.isEmpty else { return [] }
        return pointer.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map { token in
            var unescaped = ""
            var characters = token.makeIterator()
            while let character = characters.next() {
                guard character == "~" else {
                    unescaped.append(character)
                    continue
                }
                switch characters.next() {
                case "1": unescaped.append("/")
                case "0": unescaped.append("~")
                case let other?: unescaped += "~" + String(other)
                case nil: unescaped.append("~")
                }
            }
            return unescaped
        }
    }

    /// Whether a reference token is an array index: `0`, or digits with no leading zero.
    private static func isArrayIndex(_ token: String) -> Bool {
        !token.isEmpty && token.allSatisfy(\.isASCII) && token.allSatisfy(\.isNumber)
            && (token == "0" || !token.hasPrefix("0"))
    }
}

extension Diagnostic.Related {
    /// Whether this place comes before `other` in a diagnostic's related list: by file, then location, then note,
    /// as 7.4 orders a list.
    func precedes(_ other: Diagnostic.Related) -> Bool {
        if file != other.file { return Diagnostic.precedesInCodePointOrder(file, other.file) }
        let byLocation = Diagnostic.order(location, other.location)
        if byLocation != 0 { return byLocation < 0 }
        return Diagnostic.precedesInCodePointOrder(note, other.note)
    }
}
