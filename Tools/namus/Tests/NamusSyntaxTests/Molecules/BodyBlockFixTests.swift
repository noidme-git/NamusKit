import Foundation
import Testing
@testable import NamusSyntax

/// N1051's fix (spec 5.12): it deletes `body`, its `{` and its `}`, and moves the lines between them one level out.
/// It is given only where it is certain (7.6): applying it removes the error, and loses no token and no comment.
struct BodyBlockFixTests {
    @Test func theFixGivesTheSpecsOwnExample() throws {
        // 5.12's counter-example of N1051, and the text it says the fix gives.
        let blocks = try Specification.codeBlocks(in: "5.12 Syntax diagnostics")
        let input = try #require(blocks.first { $0.contains("body {") })
        let fixed = try #require(blocks.first { $0.hasPrefix("screen Home()") && !$0.contains("body") })
        #expect(try fixing(input + "\n") == fixed + "\n")
    }

    @Test(arguments: [
        // A blank line stays blank, and a block string moves whole, so its value is the same (4.11.5).
        ("component Card() {\n  body {\n    VStack {\n      Text(\"a\")\n\n      Text(\"\"\"\n        b\n"
            + "        \"\"\")\n    }\n  }\n}\n",
         "component Card() {\n  VStack {\n    Text(\"a\")\n\n    Text(\"\"\"\n      b\n      \"\"\")\n  }\n}\n"),
        // Lines that end with a carriage return and a line feed.
        ("screen A() {\r\n  body {\r\n    Text(\"a\")\r\n  }\r\n}\r\n", "screen A() {\r\n  Text(\"a\")\r\n}\r\n"),
        // Comments on their own lines inside the block, and members around it.
        ("screen A() {\n  title: \"A\"\n  body {\n    // The list.\n    List(items) {\n    }\n  }\n"
            + "  on appear {\n  }\n}\n",
         "screen A() {\n  title: \"A\"\n  // The list.\n  List(items) {\n  }\n  on appear {\n  }\n}\n")
    ])
    func theFixUnwrapsTheBlock(input: String, fixed: String) throws {
        #expect(try fixing(input) == fixed)
        #expect(parsed(fixed).errors.isEmpty)
    }

    @Test(arguments: [
        // A comment after the `{` would be lost with its line.
        "screen A() {\n  body { // the view\n    Text(\"a\")\n  }\n}\n",
        // A comment after the `}`.
        "screen A() {\n  body {\n    Text(\"a\")\n  } // the view\n}\n",
        // The block on one line.
        "screen A() {\n  body { Text(\"a\") }\n}\n",
        // `body` after the member block's `{` on its line.
        "screen A() { body {\n    Text(\"a\")\n  }\n}\n",
        // A line between that is not one level in can't move out.
        "screen A() {\n  body {\nText(\"a\")\n  }\n}\n",
        // A doc comment documents the block: it would document the first view instead.
        "screen A() {\n  /// The view.\n  body {\n    Text(\"a\")\n  }\n}\n",
        // The block's `}` is not where reading ends it: the `(` is never closed.
        "screen A() {\n  body {\n    Text(\"a\"\n  }\n}\n",
        // A `body` block inside the block: unwrapping one level would leave it, and N1051 with it.
        "screen A() {\n  body {\n    body {\n      Text(\"a\")\n    }\n  }\n}\n",
        "component Card() {\n  body {\n    // The card.\n    body  {\n      Text(\"a\")\n    }\n  }\n}\n"
    ])
    func noFixWhereTheLayoutMakesItUncertain(text: String) throws {
        let error = try #require(parsed(text).firstError)
        #expect(error.code == .bodyBlock)
        #expect(error.fix == nil)
    }

    @Test func theFixUndoesPuttingTheMembersOfAnyValidFileInABodyBlock() throws {
        // A property over the corpus: wrap the lines of a screen's or a component's member block in a `body`
        // block one level deeper, and the fix gives back the file, byte for byte.
        var wrapped = 0
        for file in SourceCorpus.validFiles {
            guard let bytes = Self.wrappingTheMembers(of: file.bytes) else { continue }
            wrapped += 1
            let error = Parser.parse(SourceFile(path: "Any.nms", bytes: bytes)).firstError
            #expect(error?.code == .bodyBlock, "\(file.path)")
            guard let fix = error?.fix else {
                Issue.record("\(file.path): no fix")
                continue
            }
            #expect(applying(fix, to: bytes) == file.bytes, "\(file.path)")
        }
        #expect(wrapped > 300)
    }

    /// The text of `text` with the fix of its first error applied.
    private func fixing(_ text: String) throws -> String? {
        let tree = parsed(text)
        #expect(tree.firstError?.code == .bodyBlock)
        let fix = try #require(tree.firstError?.fix)
        return String(bytes: applying(fix, to: tree.source.bytes), encoding: .utf8)
    }

    /// The bytes of `bytes` with `fix` applied, its last edit first, so the spans of the others still hold.
    private func applying(_ fix: Diagnostic.Fix, to bytes: [UInt8]) -> [UInt8] {
        var bytes = bytes
        for edit in fix.edits.reversed() {
            bytes.replaceSubrange(edit.span.range, with: Array(edit.text.utf8))
        }
        return bytes
    }

    /// `bytes` with the lines of its first screen's or component's member block, after the line of its `{` and
    /// before the line of its `}`, put in a `body` block one level deeper; nil when the `}` doesn't start its line,
    /// or one more level would nest the file deeper than 4.13 allows.
    private static func wrappingTheMembers(of bytes: [UInt8]) -> [UInt8]? {
        let tree = Parser.parse(SourceFile(path: "Any.nms", bytes: bytes))
        guard SyntaxReader(tree.lexed).deepestNesting < 64, let block = firstMemberBlock(in: tree.root),
              let open = block.tokens.first, let close = block.tokens.last,
              let openLineEnd = bytes[open.range.upperBound...].firstIndex(of: ASCII.lineFeed) else { return nil }
        var closeLine = close.range.lowerBound
        while closeLine > 0, [ASCII.space, ASCII.tab].contains(bytes[closeLine - 1]) {
            closeLine -= 1
        }
        guard closeLine > openLineEnd, bytes[closeLine - 1] == ASCII.lineFeed else { return nil }
        let indent = Array(bytes[closeLine..<close.range.lowerBound])
        var wrapped = Array(bytes[...openLineEnd]) + indent + Array("  body {\n".utf8)
        var lineStart = openLineEnd + 1
        while lineStart < closeLine {
            let lineEnd = bytes[lineStart...].firstIndex(of: ASCII.lineFeed) ?? closeLine - 1
            wrapped += (lineEnd == lineStart ? [] : Array("  ".utf8)) + bytes[lineStart...lineEnd]
            lineStart = lineEnd + 1
        }
        return wrapped + indent + Array("  }\n".utf8) + bytes[closeLine...]
    }

    /// The member block of the first screen or component under `node`, in the order of the file.
    private static func firstMemberBlock(in node: SyntaxNode) -> SyntaxNode? {
        for case .node(let child) in node.children {
            if [.screenDeclaration, .componentDeclaration].contains(node.kind), child.kind == .memberBlock {
                return child
            }
            if let found = firstMemberBlock(in: child) { return found }
        }
        return nil
    }
}
