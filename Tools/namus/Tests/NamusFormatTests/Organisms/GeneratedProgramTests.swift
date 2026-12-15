import Foundation
import NamusFormat
import NamusSyntax
import NamusTestSupport
import Testing

/// The four properties of 6.1 over programs generated from the grammar, in many layouts and with strings in many
/// scripts: each program reads with no error, formatting it twice gives what formatting it once gave (FP1), keeps
/// its tree (FP2), prints the same bytes however it is spaced (FP3), and keeps every comment where it stands (FP4).
/// Every string, block string, duration and comment comes out exactly as 6.9 writes it, so a literal already in the
/// canonical spelling keeps every byte. A failing program is reported with its seed, made small.
struct GeneratedProgramTests {
    /// How many programs each property is checked on.
    static let cases: UInt64 = 250

    // MARK: - The generator

    @Test func theTextPiecesAreSpelledAs6Point9Says() {
        // Each piece's canonical text is the NFC form of its written text, and pieces joined in any order stay in
        // NFC, so the canonical form of a literal is that of its pieces one after another.
        let pieces = (TextPiece.inBlocks + TextPiece.comments).filter { $0.script != .interpolation }
        for piece in pieces {
            let written = Self.value(of: piece.written)
            for canonical in [piece.canonical, piece.inBlock] {
                let value = Self.value(of: canonical)
                #expect(Self.nfc(written) == value, "\(piece.written)")
                #expect(Self.nfc(value) == value, "\(canonical)")
            }
        }
        for first in pieces {
            for second in pieces {
                let joined = Self.value(of: first.canonical) + Self.value(of: second.canonical)
                #expect(Self.nfc(joined) == joined, "\(first.canonical) then \(second.canonical)")
            }
        }
        let scripts = Set(TextPiece.strings.filter { !$0.isCanonical(inBlock: false) }.map(\.script))
        #expect(scripts.isSuperset(of: [.latin, .devanagari, .tamil, .arabic, .hebrew, .chinese, .emoji, .escapes]))
    }

    @Test(arguments: [ProgramGenerator.Spelling.canonical, .any])
    func everyGeneratedProgramReadsWithNoError(spelling: ProgramGenerator.Spelling) {
        for number in 0..<Self.cases {
            let program = ProgramGenerator.program(seed: 7_000 + number, spelling: spelling)
            guard let error = Parser.parse(program.file).firstError else { continue }
            let place = String(describing: error.location)
            Issue.record("Program \(number) of seed 7000: \(error.code), \(error.message), at \(place)\n\(program)")
            return
        }
    }

    @Test func theProgramsHoldEveryKindOfNodeAndEveryScript() {
        var kinds: Set<SyntaxKind> = []
        var text = ""
        for number in 0..<Self.cases {
            let program = ProgramGenerator.program(seed: 7_000 + number, spelling: .any)
            var pending = [Parser.parse(program.file).root]
            while let node = pending.popLast() {
                kinds.insert(node.kind)
                for case .node(let child) in node.children { pending.append(child) }
            }
            text += program.description
        }
        let missing = Set(SyntaxKind.allCases).subtracting(kinds).subtracting([.error])
        #expect(missing.isEmpty, "\(missing)")
        let scripts: [(String, ClosedRange<UInt32>)] = [
            ("Latin", 0xC0...0x17F), ("Devanagari", 0x900...0x97F), ("Tamil", 0xB80...0xBFF),
            ("Arabic", 0x600...0x6FF), ("Hebrew", 0x590...0x5FF), ("Chinese", 0x4E00...0x9FFF),
            ("emoji", 0x1F300...0x1FAFF), ("a joiner", 0x200D...0x200D), ("a variation selector", 0xFE0F...0xFE0F)
        ]
        for (script, range) in scripts {
            #expect(text.unicodeScalars.contains { range.contains($0.value) }, "\(script)")
        }
    }

    // MARK: - The four properties

    @Test(arguments: [ProgramGenerator.Spelling.canonical, .any])
    func fp1FormattingAGeneratedProgramTwiceGivesWhatFormattingItOnceGave(spelling: ProgramGenerator.Spelling) {
        Self.check(spelling, seed: 7_000) { file in
            guard let once = Self.formatted(file) else { return "refused" }
            let canonical = SourceFile(path: file.path, bytes: once)
            if let error = Parser.parse(canonical).firstError { return "the canonical form has \(error.code)" }
            return Self.formatted(canonical) == once ? nil : "formatting again changed it"
        }
    }

    @Test func fp2AGeneratedProgramKeepsItsTree() {
        Self.check(.any, seed: 7_000) { file in
            guard let once = Self.formatted(file) else { return "refused" }
            return FileMeaning(file).treeDifference(from: FileMeaning(SourceFile(path: file.path, bytes: once)))
        }
    }

    @Test func fp3AGeneratedProgramSpacedAnotherWayPrintsTheSameBytes() {
        Self.check(.any, seed: 7_000) { file in
            guard let once = Self.formatted(file) else { return "refused" }
            var random = SeededRandom(seed: 61)
            let respaced = SourceVariations.respaced(file, using: &random)
            let rewrapped = SourceVariations.rewrapped(respaced, using: &random)
            if Self.formatted(respaced) != once { return "respaced, it prints other bytes" }
            guard rewrapped.bytes.count <= Lexer.maximumFileBytes else { return nil }
            return Self.formatted(rewrapped) == once ? nil : "with lines broken anew, it prints other bytes"
        }
    }

    @Test func fp4AGeneratedProgramKeepsEveryCommentWhereItStands() {
        Self.check(.any, seed: 7_000) { file in
            guard let once = Self.formatted(file) else { return "refused" }
            return FileMeaning(file).commentDifference(from: FileMeaning(SourceFile(path: file.path, bytes: once)))
        }
    }

    @Test func noListOnOneLineEndsWithAComma() {
        // 6.2 rule 2: a trailing comma is a second spelling of a list. The canonical form has one only after the last
        // element of a broken bracket list, never before a closing bracket on the same line, whichever list it ends.
        Self.check(.any, seed: 7_000) { file in
            guard let once = Self.formatted(file) else { return "refused" }
            let canonical = SourceFile(path: file.path, bytes: once)
            let tokens = Lexer.lex(canonical).tokens.filter { $0.kind != .newline }
            let closing: Set<Token.Kind> = [
                .punctuator(.closeParenthesis), .punctuator(.closeBracket), .punctuator(.greaterThan)
            ]
            for (comma, next) in zip(tokens, tokens.dropFirst())
            where comma.kind == .punctuator(.comma) && closing.contains(next.kind) {
                let line = canonical.span(comma.range).line
                if canonical.span(next.range).line == line { return "a list on line \(line) ends with a comma" }
            }
            return nil
        }
    }

    @Test func aCommentAddedWhereverTheParserTakesOneIsKeptWhereItStands() {
        // Comments put at the ends of lines and on lines of their own: wherever the parser finds no N1035, the
        // formatter keeps each where it stands (FP4), keeps the tree (FP2), and prints a file that formats the same
        // again (FP1), however it is spaced (FP3).
        var placed = 0
        Self.check(.any, seed: 10_000) { file in
            var random = SeededRandom(seed: 67)
            let commented = SourceVariations.commented(file, using: &random)
            guard Parser.parse(commented).firstError == nil else { return nil }
            placed += 1
            guard let once = Self.formatted(commented) else { return "refused" }
            let canonical = SourceFile(path: file.path, bytes: once)
            if let difference = FileMeaning(commented).difference(from: FileMeaning(canonical)) { return difference }
            if Self.formatted(canonical) != once { return "formatting again changed it" }
            let respaced = SourceVariations.respaced(commented, using: &random)
            return Self.formatted(respaced) == once ? nil : "respaced, it prints other bytes"
        }
        #expect(placed > Int(Self.cases) / 4)
    }

    // MARK: - Literals and comments, byte for byte

    @Test func aLiteralInTheCanonicalSpellingKeepsEveryByte() {
        // FP4 and 6.9: formatting moves a string but changes no byte inside it, in any script.
        for number in 0..<Self.cases {
            let program = ProgramGenerator.program(seed: 8_000 + number, spelling: .canonical)
            guard let once = Self.formatted(program.file) else {
                Issue.record("Program \(number) of seed 8000: refused\n\(program)")
                return
            }
            let canonical = SourceFile(path: "Generated.nms", bytes: once)
            let difference = Self.literals(in: program.file).withoutComments
                .difference(from: Self.literals(in: canonical).withoutComments)
            #expect(difference == nil, "Program \(number) of seed 8000: \(difference ?? "")\n\(program)")
            if difference != nil { return }
        }
    }

    @Test func everyLiteralAndCommentIsWrittenAs6Point9Says() {
        for number in 0..<Self.cases {
            let program = ProgramGenerator.program(seed: 9_000 + number, spelling: .any)
            guard let once = Self.formatted(program.file) else {
                Issue.record("Program \(number) of seed 9000: refused\n\(program)")
                return
            }
            let printed = Self.literals(in: SourceFile(path: "Generated.nms", bytes: once))
            let expected = Literals(
                strings: Self.sorted(program.strings.map { Array($0.utf8) }),
                blockStrings: Self.sorted(program.blockStrings.map(Self.encoded)),
                durations: Self.sorted(program.durations.map { Array($0.utf8) }),
                comments: Self.sorted(program.comments.map { Array($0.utf8) }))
            let difference = expected.difference(from: printed)
            #expect(difference == nil, "Program \(number) of seed 9000: \(difference ?? "")\n\(program)")
            if difference != nil { return }
        }
    }

    // MARK: - Support

    /// Checks `property` on generated programs from `seed` on, and records the first it fails for, made small by
    /// taking out lines while the program still reads with no error and still fails.
    static func check(
        _ spelling: ProgramGenerator.Spelling, seed: UInt64, sourceLocation: SourceLocation = #_sourceLocation,
        _ property: (SourceFile) -> String?
    ) {
        for number in 0..<cases {
            let program = ProgramGenerator.program(seed: seed + number, spelling: spelling)
            guard Parser.parse(program.file).firstError == nil, property(program.file) != nil else { continue }
            let small = minimized(ProgramGenerator.lines(program.description)) { lines in
                let file = SourceFile(path: "Generated.nms", text: lines.joined(separator: "\n"))
                return Parser.parse(file).firstError == nil && property(file) != nil
            }
            let text = small.joined(separator: "\n")
            let failure = property(SourceFile(path: "Generated.nms", text: text)) ?? ""
            Issue.record(
                "Program \(number) of seed \(seed), made small: \(failure)\n\(text)", sourceLocation: sourceLocation)
            return
        }
    }

    /// The literals and comments of a file, each byte for byte, each kind sorted.
    struct Literals: Equatable {
        let strings: [[UInt8]]
        let blockStrings: [[UInt8]]
        let durations: [[UInt8]]
        let comments: [[UInt8]]

        /// The strings, block strings and durations, without the comments.
        var withoutComments: Literals {
            Literals(strings: strings, blockStrings: blockStrings, durations: durations, comments: [])
        }

        /// The first kind whose texts differ between `self`, as expected, and `printed`, with the texts only one of
        /// them holds, or nil when none differ.
        func difference(from printed: Literals) -> String? {
            let kinds = [
                ("strings", strings, printed.strings), ("block strings", blockStrings, printed.blockStrings),
                ("durations", durations, printed.durations), ("comments", comments, printed.comments)
            ]
            for (name, expected, found) in kinds where expected != found {
                let missing = expected.filter { !found.contains($0) }.map { String(decoding: $0, as: UTF8.self) }
                let extra = found.filter { !expected.contains($0) }.map { String(decoding: $0, as: UTF8.self) }
                return "\(name) differ: expected only \(missing), printed only \(extra)"
            }
            return nil
        }
    }

    /// The literals and comments of `file`.
    static func literals(in file: SourceFile) -> Literals {
        let tokens = Lexer.lex(file).tokens
        func texts(_ kind: Token.Kind) -> [[UInt8]] {
            sorted(tokens.filter { $0.kind == kind }.map { Array(file.bytes[$0.range]) })
        }
        let comments = tokens.flatMap(\.leadingTrivia).filter { $0.kind == .lineComment || $0.kind == .docComment }
        return Literals(
            strings: texts(.stringLiteral),
            blockStrings: sorted(texts(.blockStringLiteral).map { encoded(blockLines($0)) }),
            durations: texts(.durationLiteral),
            comments: sorted(comments.map { Array(file.bytes[$0.range]) }))
    }

    /// The lines of a block string's value, from its token's text: the lines between its opening `"""` and its
    /// closing one, each without the closing one's indentation.
    static func blockLines(_ text: [UInt8]) -> [String] {
        let lines = text.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        let indent = lines[lines.count - 1].prefix { $0 == UInt8(ascii: " ") }.count
        return lines.dropFirst().dropLast().map { String(decoding: $0.dropFirst(min(indent, $0.count)), as: UTF8.self) }
    }

    /// Lines as one byte string that tells no lines from one empty line.
    static func encoded(_ lines: [String]) -> [UInt8] {
        Array("\(lines.count):\(lines.joined(separator: "\n"))".utf8)
    }

    /// `texts` in byte order.
    static func sorted(_ texts: [[UInt8]]) -> [[UInt8]] {
        texts.sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// The value a piece's text stands for, each escape replaced by its character.
    static func value(of text: String) -> [Unicode.Scalar] {
        let scalars = Array(text.unicodeScalars)
        var value: [Unicode.Scalar] = []
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "\\", index + 1 < scalars.count else {
                value.append(scalars[index])
                index += 1
                continue
            }
            switch scalars[index + 1] {
            case "n": value.append("\n")
            case "t": value.append("\t")
            case "u":
                let close = scalars[index...].firstIndex(of: "}") ?? index
                let digits = String(String.UnicodeScalarView(scalars[(index + 3)..<close]))
                value.append(UInt32(digits, radix: 16).flatMap(Unicode.Scalar.init) ?? "?")
                index = close + 1
                continue
            default: value.append(scalars[index + 1])
            }
            index += 2
        }
        return value
    }

    /// The NFC form of `scalars`, by Foundation's normalization, independent of the formatter's.
    static func nfc(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        Array(String(String.UnicodeScalarView(scalars)).precomposedStringWithCanonicalMapping.unicodeScalars)
    }

    /// The canonical form of `file`, or nil when it is refused.
    static func formatted(_ file: SourceFile) -> [UInt8]? {
        if case .formatted(let bytes) = CanonicalFormat.format(file) { bytes } else { nil }
    }
}
