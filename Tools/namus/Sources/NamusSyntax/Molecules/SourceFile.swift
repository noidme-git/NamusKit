/// One source file: the path it's reported under, its bytes exactly as read, and where its lines start.
///
/// A line ends with a line feed, or a carriage return and a line feed; a carriage return alone ends no line. The file
/// makes every ``SourceSpan``, so a span's line and column always match its offsets:
///
/// ```swift
/// let file = SourceFile(path: "screens/Home.nms", text: "screen Home() {\n  Text(\"Home\")\n}\n")
/// file.span(18..<22)   // `Text`: line 2, column 3
/// ```
public struct SourceFile: Sendable {
    /// The file's path from the project's folder, folders joined by `/`, as diagnostics name it.
    public let path: String
    /// The file's bytes, exactly as read. They need not be UTF-8: reading them says when they aren't.
    public let bytes: [UInt8]
    /// The offset where each line starts: 0, then the offset after each line feed.
    private let lineStarts: [Int]

    /// A file of `bytes`, reported under `path`.
    public init(path: String, bytes: [UInt8]) {
        self.path = path
        self.bytes = bytes
        var starts = [0]
        for (offset, byte) in bytes.enumerated() where byte == 0x0A {
            starts.append(offset + 1)
        }
        lineStarts = starts
    }

    /// A file of `text`'s UTF-8 bytes, reported under `path`.
    public init(path: String, text: String) {
        self.init(path: path, bytes: Array(text.utf8))
    }

    /// The span of `range`, which lies within the file, with the line and column where it starts.
    public func span(_ range: Range<Int>) -> SourceSpan {
        precondition(range.lowerBound >= 0 && range.upperBound <= bytes.count, "The range lies outside the file.")
        let line = lineIndex(of: range.lowerBound)
        return SourceSpan(
            start: range.lowerBound,
            end: range.upperBound,
            line: line + 1,
            column: scalarCount(from: lineStarts[line], to: range.lowerBound) + 1
        )
    }

    /// The index in ``lineStarts`` of the line that holds `offset`.
    private func lineIndex(of offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lineStarts[middle] <= offset { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// How many Unicode scalars start between `start` and `end`; ill-formed bytes count one for each maximal subpart.
    private func scalarCount(from start: Int, to end: Int) -> Int {
        var count = 0
        var offset = start
        while offset < end {
            offset += UTF8Decoding.step(in: bytes, at: offset).length
            count += 1
        }
        return count
    }
}
