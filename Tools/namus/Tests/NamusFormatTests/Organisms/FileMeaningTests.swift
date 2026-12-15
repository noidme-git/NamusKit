import NamusSyntax
import Testing

/// The checks of FP2 and FP4 can fail: ``FileMeaning`` tells apart two files that differ in what 6.1 keeps, and
/// equates two that differ only as 6.2 lets the formatter change them.
struct FileMeaningTests {
    /// Two files, and whether their trees and their comments are the same to FP2 and FP4.
    struct Pair: Sendable, CustomStringConvertible {
        let description: String
        let before: String
        let after: String
        let sameTree: Bool
        let sameComments: Bool
    }

    static let pairs: [Pair] = [
        Pair(description: "members of two kinds reordered",
             before: "screen A() {\n  Text(\"a\")\n  title: \"A\"\n}\n",
             after: "screen A() {\n  title: \"A\"\n\n  Text(\"a\")\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "two properties swapped",
             before: "screen A() {\n  title: \"A\"\n  subtitle: \"B\"\n}\n",
             after: "screen A() {\n  subtitle: \"B\"\n  title: \"A\"\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "two statements swapped",
             before: "screen A() {\n  action go() {\n    a()\n    b()\n  }\n}\n",
             after: "screen A() {\n  action go() {\n    b()\n    a()\n  }\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "a view and a handler in a call's block reordered, modifiers reordered, `()` left out",
             before: "screen A() {\n  Card() {\n    on tap { go() }\n    Text(\"a\")\n  }\n"
                 + "  .padding(.small)\n  .bold()\n}\n",
             after: "screen A() {\n  Card {\n    Text(\"a\")\n    on tap { go() }\n  }\n"
                 + "  .bold()\n  .padding(.small)\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "imports sorted, a trailing comma, a duration and a string spelled another way",
             before: "import b \"b\"\nimport a \"a\"\n\nfunc f() -> duration {\n"
                 + "  return g([1, 2,], 120s, \"caf\\u{e9}\")\n}\n",
             after: "import a \"a\"\nimport b \"b\"\n\nfunc f() -> duration {\n  return g([1, 2], 2m, \"café\")\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "a string's value changed",
             before: "func f() -> string {\n  return \"cafe\"\n}\n",
             after: "func f() -> string {\n  return \"café\"\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "parentheses taken out",
             before: "func f(a: integer) -> integer {\n  return (a)\n}\n",
             after: "func f(a: integer) -> integer {\n  return a\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "a comment moved to the next statement",
             before: "screen A() {\n  action go() {\n    // first\n    a()\n    b()\n  }\n}\n",
             after: "screen A() {\n  action go() {\n    a()\n    // first\n    b()\n  }\n}\n",
             sameTree: true, sameComments: false),
        Pair(description: "a comment at a statement's end moved to the next one's start",
             before: "screen A() {\n  action go() {\n    a() // first\n    b()\n  }\n}\n",
             after: "screen A() {\n  action go() {\n    a()\n    // first\n    b()\n  }\n}\n",
             sameTree: true, sameComments: false),
        Pair(description: "a comment after `{`, which leads the first member, printed above another",
             before: "screen A() { // first\n  Text(\"a\")\n  // the title\n  title: \"A\"\n}\n",
             after: "screen A() {\n  // first\n  // the title\n  title: \"A\"\n\n  Text(\"a\")\n}\n",
             sameTree: true, sameComments: false),
        Pair(description: "a comment after the last modifier, which moves with it when modifiers are reordered",
             before: "screen A() {\n  Text(\"a\")\n    .padding(.small)\n    .bold() // b\n}\n",
             after: "screen A() {\n  Text(\"a\")\n    .bold() // b\n    .padding(.small)\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "a source's type removed (6.2 item 7)",
             before: "screen A() {\n  source s: loadable<list<string>> = feeds.posts()\n}\n",
             after: "screen A() {\n  source s = feeds.posts()\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "a source's value changed while its type is removed",
             before: "screen A() {\n  source s: loadable<Post> = feeds.post()\n}\n",
             after: "screen A() {\n  source s = feeds.posts()\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "a `try` before `await` removed (6.2 item 8)",
             before: "screen A() {\n  action go() {\n    try await shop.add()\n"
                 + "    let n = try await shop.count()\n  }\n}\n",
             after: "screen A() {\n  action go() {\n    await shop.add()\n    let n = await shop.count()\n  }\n}\n",
             sameTree: true, sameComments: true),
        Pair(description: "`try?` removed, which is not a second spelling",
             before: "screen A() {\n  action go() {\n    try? await shop.add()\n  }\n}\n",
             after: "screen A() {\n  action go() {\n    await shop.add()\n  }\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "a persist state moved past a state, which is the same kind",
             before: "screen A() {\n  persist state a: integer plain = 0\n  state b: integer plain = 0\n}\n",
             after: "screen A() {\n  state b: integer plain = 0\n  persist state a: integer plain = 0\n}\n",
             sameTree: false, sameComments: true),
        Pair(description: "a header that became a leading comment",
             before: "// Shop.\n\nscreen A() {}\n",
             after: "// Shop.\nscreen A() {}\n",
             sameTree: true, sameComments: false),
        Pair(description: "a comment that dangles in an arm, before the next `case`",
             before: "screen A(s: S plain) {\n  match s {\n    case .a => Text(\"a\")\n"
                 + "    // more\n    case .b => Text(\"b\")\n  }\n}\n",
             after: "screen A(s: S plain) {\n  match s {\n    case .a =>\n      Text(\"a\")\n"
                 + "      // more\n    case .b => Text(\"b\")\n  }\n}\n",
             sameTree: true, sameComments: true)
    ]

    @Test(arguments: pairs)
    func fileMeaningTellsWhatFormattingMayChange(_ pair: Pair) throws {
        let before = SourceFile(path: "A.nms", text: pair.before)
        let after = SourceFile(path: "A.nms", text: pair.after)
        try #require(Parser.parse(before).firstError == nil)
        try #require(Parser.parse(after).firstError == nil)
        #expect((FileMeaning(before).tree == FileMeaning(after).tree) == pair.sameTree)
        #expect((FileMeaning(before).comments == FileMeaning(after).comments) == pair.sameComments)
    }
}
