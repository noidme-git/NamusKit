/// A run of a source file's bytes: where it starts and ends, and the line and column where it starts.
///
/// Offsets count the file's UTF-8 bytes from 0, and ``end`` is not included, so an empty span points between two
/// characters and the end of a file is the empty span at its length. Lines count from 1. Columns count Unicode
/// scalars from the start of the line, from 1, so a tab is one column and a letter written with three code points is
/// three. A tool that shows other units, such as UTF-16 code units, converts at its own edge.
///
/// A ``SourceFile`` makes spans, so the line and column always match the offsets.
public struct SourceSpan: Hashable, Sendable {
    /// The offset of the first byte, from 0.
    public let start: Int
    /// The offset just after the last byte.
    public let end: Int
    /// The line of ``start``, from 1.
    public let line: Int
    /// The column of ``start``, in Unicode scalars, from 1.
    public let column: Int

    /// The bytes the span covers.
    public var range: Range<Int> { start..<end }

    init(start: Int, end: Int, line: Int, column: Int) {
        self.start = start
        self.end = end
        self.line = line
        self.column = column
    }
}
