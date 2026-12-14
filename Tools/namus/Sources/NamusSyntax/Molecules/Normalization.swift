/// Normalization Form C as Unicode Standard Annex #15 defines it, with the Unicode 16.0.0 data the spec pins (4.4):
/// enough to tell whether text is in NFC, and what its NFC form is.
enum Normalization {
    /// Whether `text` is in NFC. Text whose code points all lie below U+0300 always is: nothing there decomposes
    /// into a sequence that composes differently, and no combining mark is that low.
    static func isNFC(_ text: some StringProtocol) -> Bool {
        let scalars = text.unicodeScalars.map(\.value)
        if scalars.allSatisfy({ $0 < 0x300 }) { return true }
        return nfc(scalars) == scalars
    }

    /// The NFC form of the code points: the full canonical decomposition, put in canonical order, then composed.
    static func nfc(_ scalars: [UInt32]) -> [UInt32] {
        compose(canonicallyOrdered(decomposed(scalars)))
    }

    // MARK: - The three steps

    private static func decomposed(_ scalars: [UInt32]) -> [UInt32] {
        var result: [UInt32] = []
        result.reserveCapacity(scalars.count)
        for scalar in scalars {
            if let syllable = Hangul.decomposition(of: scalar) {
                result += syllable
            } else if let mapping = Tables.decompositions[scalar] {
                result += mapping
            } else {
                result.append(scalar)
            }
        }
        return result
    }

    /// Each run of non-starters sorted by combining class, keeping the order of equal classes. Each run is sorted on
    /// its own, by class and then by place in the run, so a run of n marks takes n log n steps in any order: a file
    /// at the size limit can hold a run of tens of thousands.
    private static func canonicallyOrdered(_ scalars: [UInt32]) -> [UInt32] {
        var result = scalars
        var start = 0
        while start < result.count {
            guard combiningClass(of: result[start]) != 0 else {
                start += 1
                continue
            }
            var end = start + 1
            while end < result.count, combiningClass(of: result[end]) != 0 { end += 1 }
            if end - start > 1 {
                let run = result[start..<end].enumerated()
                    .map { (mark: $0.element, value: combiningClass(of: $0.element), place: $0.offset) }
                    .sorted { ($0.value, $0.place) < ($1.value, $1.place) }
                result.replaceSubrange(start..<end, with: run.map(\.mark))
            }
            start = end
        }
        return result
    }

    /// The canonical composition algorithm: each character joins the last starter before it when nothing between
    /// them blocks it and the pair has a primary composite.
    private static func compose(_ scalars: [UInt32]) -> [UInt32] {
        var result: [UInt32] = []
        result.reserveCapacity(scalars.count)
        var starter: Int?
        var lastClass: UInt8 = 0
        for scalar in scalars {
            let value = combiningClass(of: scalar)
            if let starter {
                let adjacent = result.count - 1 == starter
                if adjacent || lastClass < value, let composite = composite(of: result[starter], and: scalar) {
                    result[starter] = composite
                    continue
                }
            }
            result.append(scalar)
            if value == 0 {
                starter = result.count - 1
                lastClass = 0
            } else {
                lastClass = value
            }
        }
        return result
    }

    // MARK: - Data

    private static func combiningClass(of scalar: UInt32) -> UInt8 {
        scalar < 0x300 ? 0 : Tables.combiningClasses[scalar] ?? 0
    }

    private static func composite(of first: UInt32, and second: UInt32) -> UInt32? {
        Hangul.composite(of: first, and: second) ?? Tables.compositions[UInt64(first) << 32 | UInt64(second)]
    }

    /// The tables of ``UnicodeTables``, read once.
    private enum Tables {
        static let combiningClasses: [UInt32: UInt8] = {
            var classes: [UInt32: UInt8] = [:]
            for entry in entries(UnicodeTables.combiningClasses) where entry.count == 3 {
                for point in entry[0]...entry[1] { classes[point] = UInt8(entry[2]) }
            }
            return classes
        }()

        static let decompositions: [UInt32: [UInt32]] = {
            var mappings: [UInt32: [UInt32]] = [:]
            for entry in entries(UnicodeTables.decompositions) where entry.count >= 2 {
                mappings[entry[0]] = Array(entry.dropFirst())
            }
            return mappings
        }()

        static let compositions: [UInt64: UInt32] = {
            var pairs: [UInt64: UInt32] = [:]
            for entry in entries(UnicodeTables.compositions) where entry.count == 3 {
                pairs[UInt64(entry[0]) << 32 | UInt64(entry[1])] = entry[2]
            }
            return pairs
        }()

        /// The entries of a table: each a list of hexadecimal numbers.
        private static func entries(_ table: String) -> [[UInt32]] {
            table.split(separator: ";").map { entry in
                entry.split(whereSeparator: \.isWhitespace).compactMap { UInt32($0, radix: 16) }
            }
        }
    }

    /// Hangul syllables, which compose and decompose by arithmetic (Unicode 3.12).
    private enum Hangul {
        static let syllableBase: UInt32 = 0xAC00
        static let leadingBase: UInt32 = 0x1100
        static let vowelBase: UInt32 = 0x1161
        static let trailingBase: UInt32 = 0x11A7
        static let vowelCount: UInt32 = 21
        static let trailingCount: UInt32 = 28
        static let syllableCount: UInt32 = 11_172

        static func decomposition(of scalar: UInt32) -> [UInt32]? {
            guard scalar >= syllableBase, scalar < syllableBase + syllableCount else { return nil }
            let index = scalar - syllableBase
            let leading = leadingBase + index / (vowelCount * trailingCount)
            let vowel = vowelBase + index % (vowelCount * trailingCount) / trailingCount
            let trailing = index % trailingCount
            return trailing == 0 ? [leading, vowel] : [leading, vowel, trailingBase + trailing]
        }

        static func composite(of first: UInt32, and second: UInt32) -> UInt32? {
            if first >= leadingBase, first < leadingBase + 19, second >= vowelBase, second < vowelBase + vowelCount {
                return syllableBase + ((first - leadingBase) * vowelCount + second - vowelBase) * trailingCount
            }
            if first >= syllableBase, first < syllableBase + syllableCount, (first - syllableBase) % trailingCount == 0,
               second > trailingBase, second < trailingBase + trailingCount {
                return first + second - trailingBase
            }
            return nil
        }
    }
}
