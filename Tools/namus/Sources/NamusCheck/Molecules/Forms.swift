import NamusKitLanguage

/// The forms that 8.12 gives values written in the source, each a test of a string. A **letter** is an ASCII
/// letter, a **small letter** `a` to `z`, a **capital** `A` to `Z` and a **digit** `0` to `9`.
enum Forms {
    /// Whether `text` is an identifier of 0.1 §2: lower camel case ASCII, 1 to 48 characters.
    static func isIdentifier(_ text: String) -> Bool {
        Identifier(rawValue: text) != nil
    }

    /// Whether `text` is URL text: one or more letters, digits, `.`, `_`, `~` and `-`, not only `.`.
    static func isURLText(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        return !scalars.isEmpty && scalars.contains { $0 != "." }
            && scalars.allSatisfy { isLetterOrDigit($0) || ".~_-".unicodeScalars.contains($0) }
    }

    /// Whether `text` names a bundled content file (8.8.5): a small letter, then at most 47 letters, digits and
    /// `-`.
    static func isBundledName(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, ("a"..."z").contains(first), scalars.count <= 48 else { return false }
        return scalars.allSatisfy { isLetterOrDigit($0) || $0 == "-" }
    }

    /// Whether `scalar` is an ASCII letter or digit.
    static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }

    /// Whether `text` is a locale: 2 or 3 small letters; then, optionally, `-` and a script of a capital and 3
    /// small letters; then, optionally, `-` and a region of 2 capitals.
    static func isLocale(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Array($0.unicodeScalars) }
        guard let language = parts.first, (2...3).contains(language.count), language.allSatisfy(isSmall) else {
            return false
        }
        var rest = parts.dropFirst()
        if let script = rest.first, script.count == 4, isCapital(script[0]), script.dropFirst().allSatisfy(isSmall) {
            rest = rest.dropFirst()
        }
        if let region = rest.first, region.count == 2, region.allSatisfy(isCapital) {
            rest = rest.dropFirst()
        }
        return rest.isEmpty
    }

    /// Whether `text` is a tab's `systemImage`: 1 to 6 runs of small letters and digits, joined by `.`.
    static func isSystemImage(_ text: String) -> Bool {
        let runs = text.split(separator: ".", omittingEmptySubsequences: false)
        return (1...6).contains(runs.count) && runs.allSatisfy { run in
            !run.isEmpty && run.unicodeScalars.allSatisfy { isSmall($0) || ("0"..."9").contains($0) }
        }
    }

    /// Whether `text` is a host: two or more labels joined by `.`, each of 1 to 63 small letters, digits and `-`,
    /// with no `-` first or last.
    static func isHost(_ text: Substring) -> Bool {
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy { label in
            let scalars = Array(label.unicodeScalars)
            return (1...63).contains(scalars.count) && scalars.first != "-" && scalars.last != "-"
                && scalars.allSatisfy { isSmall($0) || ("0"..."9").contains($0) || $0 == "-" }
        }
    }

    /// Whether `text` is a backend's `baseURL`: `https://`, a host, optionally `:` and 1 to 5 digits, then any
    /// number of `/` and URL text, then `/`.
    static func isBaseURL(_ text: String) -> Bool {
        guard text.hasPrefix("https://"), text.hasSuffix("/") else { return false }
        let parts = text.dropFirst("https://".count).dropLast().split(separator: "/", omittingEmptySubsequences: false)
        guard let authority = parts.first else { return false }
        let hostAndPort = authority.split(separator: ":", omittingEmptySubsequences: false)
        guard isHost(hostAndPort[0]), hostAndPort.count <= 2 else { return false }
        if hostAndPort.count == 2 {
            let port = hostAndPort[1].unicodeScalars
            guard (1...5).contains(port.count), port.allSatisfy({ ("0"..."9").contains($0) }) else { return false }
        }
        return parts.dropFirst().allSatisfy { isURLText(String($0)) }
    }

    /// Whether the parts of a link's `url`, each its text or nil for an interpolation, have its form: `https://`, a
    /// host, then any number of parts, each a `/` and then either URL text or one interpolation that fills the whole
    /// part, then an optional `/`.
    static func isLinkURL(_ parts: [String?]) -> Bool {
        guard case .some(let first)? = parts.first, first.hasPrefix("https://") else { return false }
        var segments: [[String?]] = [[]]
        for part in [String?](arrayLiteral: String(first.dropFirst("https://".count))) + parts.dropFirst() {
            guard let text = part else {
                segments[segments.count - 1].append(nil)
                continue
            }
            for (index, piece) in text.split(separator: "/", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { segments.append([]) }
                if !piece.isEmpty { segments[segments.count - 1].append(String(piece)) }
            }
        }
        if segments.count > 1, segments.last?.isEmpty == true { segments.removeLast() }
        guard case .some(let host)? = segments.first?.first, segments[0].count == 1, isHost(Substring(host)) else {
            return false
        }
        return segments.dropFirst().allSatisfy { segment in
            segment.count == 1 && (segment[0] == nil || segment[0].map(isURLText) == true)
        }
    }

    /// Whether `text` names a string table: a capital, then at most 31 letters and digits.
    static func isStringTable(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard let first = scalars.first, isCapital(first), scalars.count <= 32 else { return false }
        return scalars.allSatisfy(isLetterOrDigit)
    }

    /// Whether the parts of a deep link's pattern, each its text or nil for an interpolation, have its form: a small
    /// letter and at most 31 small letters, digits, `+`, `.` and `-`; then `://`; then letters, digits, `/`, `.`,
    /// `_`, `-` and interpolations.
    static func isDeepLinkPattern(_ parts: [String?]) -> Bool {
        guard case .some(let first)? = parts.first, let separator = first.firstRange(of: "://") else { return false }
        let scheme = Array(first[..<separator.lowerBound].unicodeScalars)
        guard let letter = scheme.first, isSmall(letter), scheme.count <= 32,
              scheme.allSatisfy({ isSmall($0) || ("0"..."9").contains($0) || "+.-".unicodeScalars.contains($0) })
        else { return false }
        let rest = [String(first[separator.upperBound...])] + parts.dropFirst().compactMap { $0 }
        return rest.allSatisfy { text in
            text.unicodeScalars.allSatisfy { isLetterOrDigit($0) || "/._-".unicodeScalars.contains($0) }
        }
    }

    /// Whether `scalar` is a small letter.
    private static func isSmall(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar)
    }

    /// Whether `scalar` is a capital.
    private static func isCapital(_ scalar: Unicode.Scalar) -> Bool {
        ("A"..."Z").contains(scalar)
    }
}
