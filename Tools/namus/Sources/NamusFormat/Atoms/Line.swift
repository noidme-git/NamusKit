/// One line of a printed file (spec 6.3): its indentation, its text and the trailing comment that ends it.
struct Line: Equatable {
    /// The widest a line may be, in Unicode scalars, where 6.5 gives it a place to break.
    static let widthLimit = 100

    /// The spaces before the text.
    var indent: Int
    /// The text, with no line end.
    var text: String
    /// A trailing comment, from its `//`: printed after one space, and not counted in the width.
    var comment: String?
    /// Further comments that trailed the same token, as a `,` on its own line after an element can make: each is
    /// printed on a line of its own after this one, at its indentation.
    var extraComments: [String] = []
    /// Whether the line is part of a block string's value, which keeps its own layout and never moves.
    var isBlockStringContent = false

    /// A blank line.
    static let blank = Line(indent: 0, text: "")

    init(indent: Int, text: String, comment: String? = nil, isBlockStringContent: Bool = false) {
        self.indent = indent
        self.text = text
        self.comment = comment
        self.isBlockStringContent = isBlockStringContent
    }

    /// The width 6.3 counts: the indentation and the text in Unicode scalars; a trailing comment doesn't count.
    var width: Int { indent + text.unicodeScalars.count }

    /// The line as the file holds it, without its line end: no indentation on an empty line, and no space at its end.
    var printed: String {
        let indentation = String(repeating: " ", count: indent)
        let body = text.isEmpty ? (comment ?? "") : text + (comment.map { " " + $0 } ?? "")
        return ([body.isEmpty ? "" : indentation + body] + extraComments.map { indentation + $0 })
            .joined(separator: "\n")
    }
}
