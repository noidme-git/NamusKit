import NamusSyntax
import NamusTestSupport

/// A program written from the grammar of chapter 5, with what the canonical format must write for each of its
/// literals and comments.
struct GeneratedProgram: CustomStringConvertible {
    /// The program as its source.
    let file: SourceFile
    /// Each string literal as the canonical format writes it, quotes included.
    let strings: [String]
    /// The lines of each block string's value as the canonical format writes them, without their indentation.
    let blockStrings: [[String]]
    /// Each duration literal as the canonical format writes it.
    let durations: [String]
    /// Each comment as the canonical format writes it, from its `//`.
    let comments: [String]

    var description: String { String(decoding: file.bytes, as: UTF8.self) }
}

/// Writes random programs that read with no error, from the grammar of chapter 5: every kind of declaration, member,
/// statement, expression, type and view, with comments where 6.8 places them, and in a layout the canonical format
/// changes: members, modifiers, imports and call-block items out of order, empty `()` before a block, trailing commas
/// on one line, lists broken anywhere, blank lines anywhere, and literals spelled other ways (6.2). Its strings are in
/// many scripts, and it records how the canonical format must write each literal and comment (6.9), so a test can
/// check every byte of them.
///
/// No method passes the result of a mutating call straight to another mutating call: each goes through a local
/// first, so no two accesses to the generator overlap.
struct ProgramGenerator {
    /// How the generator spells strings, block strings and durations.
    enum Spelling: Sendable {
        /// As the canonical format writes them, so formatting must change no byte inside them.
        case canonical
        /// Any way the lexer reads, so formatting must write each one as 6.9 says.
        case any
    }

    /// The source of every choice.
    var random: SeededRandom
    /// How literals are spelled.
    let spelling: Spelling
    /// How many more blocks may nest inside the one being written.
    var depth = 3
    /// How many more operators, calls and brackets an expression may nest.
    var expressionDepth = 3
    /// Each string literal written, as the canonical format writes it.
    var strings: [String] = []
    /// The canonical lines of each block string written.
    var blockStrings: [[String]] = []
    /// Each duration written, as the canonical format writes it.
    var durations: [String] = []
    /// Each comment written, as the canonical format writes it.
    var comments: [String] = []

    /// The program that `seed` makes.
    static func program(seed: UInt64, spelling: Spelling) -> GeneratedProgram {
        var generator = ProgramGenerator(random: SeededRandom(seed: seed), spelling: spelling)
        let lines = generator.file()
        let text = lines.joined(separator: "\n") + (generator.chance(80) ? "\n" : "")
        return GeneratedProgram(
            file: SourceFile(path: "Generated.nms", text: text), strings: generator.strings,
            blockStrings: generator.blockStrings, durations: generator.durations, comments: generator.comments)
    }

    // MARK: - Choices

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        Int.random(in: 0..<100, using: &random) < percent
    }

    /// One of `items`.
    mutating func pick<Item>(_ items: [Item]) -> Item {
        items[Int.random(in: 0..<items.count, using: &random)]
    }

    /// A number in `range`.
    mutating func number(_ range: ClosedRange<Int>) -> Int {
        Int.random(in: range, using: &random)
    }

    /// Between `range.lowerBound` and `range.upperBound` results of `make`, in order.
    mutating func some<Item>(_ range: ClosedRange<Int>, _ make: (inout Self) -> Item) -> [Item] {
        let count = number(range)
        var items: [Item] = []
        for _ in 0..<count { items.append(make(&self)) }
        return items
    }

    /// What `make` writes with one level less of expression nesting left.
    mutating func nested<Item>(_ make: (inout Self) -> Item) -> Item {
        expressionDepth -= 1
        defer { expressionDepth += 1 }
        return make(&self)
    }

    /// What `make` writes with one level less of block nesting left.
    mutating func inBlock<Item>(_ make: (inout Self) -> Item) -> Item {
        depth -= 1
        defer { depth += 1 }
        return make(&self)
    }

    // MARK: - Names

    static let identifiers = [
        "count", "items", "total", "price", "label", "isOn", "amount", "rows", "query", "score", "note", "trip",
        "seat", "track", "volume", "lesson", "steps", "pace", "balance", "forecast", "city", "draft", "tags", "level"
    ]
    static let typeNames = [
        "Product", "Trip", "Lesson", "Track", "Forecast", "Note", "Seat", "Order", "Reading", "Station", "Route"
    ]
    static let views = [
        "Text", "Button", "VStack", "HStack", "ScrollView", "Image", "ProgressView", "Toggle", "Stepper", "EmptyState",
        "Card", "Badge", "Spacer"
    ]
    static let slotNames = ["content", "actions", "header", "footer", "detail"]
    /// Case names: after the `.` of an implicit member or a pattern, keywords and reserved words are case names too
    /// (5.9, A23).
    static let caseNames = [
        "small", "large", "loading", "loaded", "failed", "empty", "idle", "offline", "private", "default", "new", "in"
    ]

    /// A name that is no keyword.
    mutating func identifier() -> String { pick(Self.identifiers) }

    /// A type's name.
    mutating func typeName() -> String { pick(Self.typeNames) }

    /// Names joined by `.`.
    mutating func namePath() -> String {
        let first = identifier()
        let rest = some(0...2) { $0.identifier() }
        return ([first] + rest).joined(separator: ".")
    }

    // MARK: - Literals

    /// A string literal as the source writes it, after recording how the canonical format writes it.
    mutating func stringLiteral() -> String {
        let pieces = some(0...4) { $0.piece(inBlock: false) }
        let separator = chance(50) ? " " : ""
        strings.append("\"" + pieces.map(\.canonical).joined(separator: separator) + "\"")
        return "\"" + pieces.map(\.written).joined(separator: separator) + "\""
    }

    /// An import's path as the source writes it, after recording how the canonical format writes it.
    mutating func importPath() -> String {
        let paths = [
            ("kits/text", "kits/text"), ("travel/maps", "travel/maps"), ("notes/sync", "notes/sync"),
            ("weather/charts", "weather/charts"), ("caf\u{E9}/menu", "caf\u{E9}/menu"),
            (#"caf\u{e9}/menu"#, "caf\u{E9}/menu"), ("cafe\u{301}/menu", "caf\u{E9}/menu")
        ]
        let candidates = spelling == .any
            ? paths : paths.filter { $0.0.unicodeScalars.elementsEqual($0.1.unicodeScalars) }
        let (written, canonical) = pick(candidates)
        strings.append("\"" + canonical + "\"")
        return "\"" + written + "\""
    }

    /// A piece of a literal's text, in the spelling the generator writes.
    private mutating func piece(inBlock: Bool) -> TextPiece {
        switch (spelling, inBlock) {
        case (.canonical, false): pick(TextPiece.canonicalInStrings)
        case (.canonical, true): pick(TextPiece.canonicalInBlocks)
        case (.any, false): pick(TextPiece.strings)
        case (.any, true): pick(TextPiece.inBlocks)
        }
    }

    /// A block string literal as the source writes it, after recording the lines of its value as the canonical
    /// format writes them: each line's last space is written `\u{20}` (6.9).
    mutating func blockStringLiteral() -> String {
        let closing = String(repeating: " ", count: number(0...4))
        var written: [String] = []
        var canonical: [String] = []
        for _ in 0..<number(0...3) {
            guard !chance(15) else {
                written.append("")
                canonical.append("")
                continue
            }
            let lead = chance(15) ? String(repeating: " ", count: number(1...3)) : ""
            let pieces = some(1...3) { $0.piece(inBlock: true) }
            var line = lead + pieces.map(\.written).joined(separator: " ")
            var value = lead + pieces.map(\.inBlock).joined(separator: " ")
            if chance(15) {
                line += spelling == .any && chance(50) ? #"\u{0020}"# : #"\u{20}"#
                value += " "
            }
            written.append(closing + line)
            canonical += value.split(separator: "\n", omittingEmptySubsequences: false).map { part in
                part.unicodeScalars.last == " " ? String(part.unicodeScalars.dropLast()) + #"\u{20}"# : String(part)
            }
        }
        // A value of one empty line is the empty value, which has no line (4.11.5, 6.9): the canonical spelling
        // writes no line for it.
        if canonical == [""] {
            canonical = []
            if spelling == .canonical { written = [] }
        }
        blockStrings.append(canonical)
        let opening = "\"\"\"" + (spelling == .any && chance(20) ? "  " : "")
        return ([opening] + written + [closing + "\"\"\""]).joined(separator: "\n")
    }

    /// A duration as the source writes it, after recording how the canonical format writes it: in the largest unit
    /// that divides it, and as written when it is over the limit (6.9).
    mutating func duration() -> String {
        let canonical = ["0s", "30s", "90s", "5m", "45m", "1h", "2h", "9999h", "599999m", "35999999s", "36000000s"]
        let respelled = [
            ("120s", "2m"), ("60m", "1h"), ("0m", "0s"), ("0h", "0s"), ("3600s", "1h"), ("7200s", "2h"),
            ("5400s", "90m"), ("86400s", "24h"), ("1440m", "24h"), ("600000m", "600000m")
        ]
        let (written, printed) = spelling == .any && chance(40) ? pick(respelled) : pick(canonical.map { ($0, $0) })
        durations.append(printed)
        return written
    }

    /// An integer literal.
    mutating func integer() -> String { pick(["0", "1", "7", "42", "280", "1000", "65536"]) }

    /// A decimal literal.
    mutating func decimal() -> String { pick(["0.5", "2.75", "499.00", "1.0"]) }

    /// A GenHash.
    mutating func genHash() -> String {
        let digits = some(64...64) { $0.pick(Array("0123456789abcdef")) }
        return "@sha256:" + String(digits)
    }

    // MARK: - Comments and layout

    /// A comment as the source writes it, after recording how the canonical format writes it: in NFC, with no white
    /// space at its end (6.9).
    mutating func comment(doc: Bool = false) -> String {
        let text = pick(TextPiece.comments)
        let marker = (doc ? "///" : "//") + (chance(85) ? " " : "")
        var canonical = Array((marker + text.canonical).unicodeScalars)
        while canonical.last == " " { canonical.removeLast() }
        comments.append(String(String.UnicodeScalarView(canonical)))
        let end = chance(15) ? pick([" ", "  ", "\t"]) : ""
        return marker + text.written + end
    }

    /// The lines before an item: now and then a blank line and own-line comments, and doc comments directly above
    /// it where 6.8 allows them.
    mutating func leading(doc allowsDoc: Bool = false) -> [String] {
        var lines: [String] = chance(15) ? [""] : []
        if chance(20) {
            lines += some(1...2) { $0.comment() }
            if chance(20) { lines.append("") }
        }
        if allowsDoc, chance(12) { lines += some(1...2) { $0.comment(doc: true) } }
        return lines
    }

    /// `lines` with now and then a comment at the end of the last, unless it ends with one already: a second would
    /// be part of the first. No text the generator writes holds `//` but a comment.
    mutating func trailing(_ lines: [String]) -> [String] {
        guard chance(15), let last = lines.last, !last.contains("//") else { return lines }
        let text = comment()
        return Array(lines.dropLast()) + [last + " " + text]
    }

    /// `header`, then a block of `items` one level in, with now and then a comment after `{`, a blank line at its
    /// start or end, or a comment that dangles before `}`. An empty block is written `{}` or over two lines.
    mutating func braced(_ header: String, _ items: [[String]]) -> [String] {
        let opening = header.isEmpty ? "{" : header + " {"
        if items.isEmpty, chance(60) { return [opening + "}"] }
        var lines = [opening]
        if chance(10) { lines[0] += " " + comment() }
        if chance(8) { lines.append("") }
        for item in items { lines += Self.indented(item) }
        if chance(10) {
            let dangling = comment()
            lines += Self.indented([dangling])
        }
        if chance(8) { lines.append("") }
        return lines + ["}"]
    }

    /// Between `range.lowerBound` and `range.upperBound` items of a list, each from `make`, with the lines before it
    /// and now and then a comment after it.
    mutating func items(_ range: ClosedRange<Int>, doc: Bool = false, _ make: (inout Self) -> [String]) -> [[String]] {
        let count = number(range)
        var items: [[String]] = []
        for _ in 0..<count {
            let before = leading(doc: doc)
            let item = make(&self)
            let after = trailing(item)
            items.append(before + after)
        }
        return items
    }

    /// The lines of `text`.
    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// `first` with `keyword` and `next` after its last line: `} else {`.
    static func chained(_ first: [String], _ keyword: String, _ next: [String]) -> [String] {
        Array(first.dropLast()) + [first[first.count - 1] + " " + keyword + " " + next[0]] + Array(next.dropFirst())
    }

    /// `lines` one level in; an empty line stays empty, so a block string's value keeps its empty lines.
    static func indented(_ lines: [String]) -> [String] {
        lines.map { $0.isEmpty ? $0 : "  " + $0 }
    }

    /// `text` with its lines after the first one level in.
    static func shifted(_ text: String) -> String {
        let parts = lines(text)
        return ([parts[0]] + indented(Array(parts.dropFirst()))).joined(separator: "\n")
    }

    /// The elements of a list that never breaks between `open` and `close`, on one line, now and then with a comma at
    /// the end (3.3's CommaList): type parameters and arguments, a function type's parameters, payload and pattern
    /// names.
    mutating func oneLineList(_ open: String, _ elements: [String], _ close: String) -> String {
        open + elements.joined(separator: ", ") + (!elements.isEmpty && chance(12) ? "," : "") + close
    }

    /// The elements of a bracket list between `open` and `close`: on one line, now and then with a comma at the
    /// end, or broken over lines, with comments after the opening bracket, after elements and on their own lines.
    mutating func bracketList(_ open: String, _ elements: [String], _ close: String) -> String {
        guard !elements.isEmpty else { return open + close }
        guard chance(25) else {
            return open + elements.joined(separator: ", ") + (chance(12) ? "," : "") + close
        }
        var lines = [open]
        if chance(20) { lines[0] += " " + comment() }
        for (index, element) in elements.enumerated() {
            if chance(10) { lines.append("  " + comment()) }
            if chance(5) { lines.append("") }
            var line = "  " + Self.shifted(element) + (index < elements.count - 1 || chance(50) ? "," : "")
            if chance(15) { line += " " + comment() }
            lines.append(line)
        }
        if chance(10) { lines.append("  " + comment()) }
        return (lines + [close]).joined(separator: "\n")
    }
}
