/// Text that breaks code which assumes every character is one byte, one code point, left to right, or printable: for
/// tests of anything that stores, counts, trims, truncates, sorts, searches or shows people's words.
///
/// ```swift
/// @Test(arguments: SampleText.edgeCases)
/// func aDraftSurvivesSavingAndLoading(_ text: String) throws {
///     try drafts.save(text)
///     #expect(try drafts.load() == text)
/// }
/// ```
public enum SampleText {
    /// No text at all.
    public static let empty = ""

    /// Only spaces, a tab and a line break, which look empty but aren't.
    public static let whitespace = " \t\n "

    /// A family emoji: one character made of seven code points joined by zero-width joiners, and 25 bytes of UTF-8.
    public static let joinedEmoji = "👩‍👩‍👧‍👦"

    /// A flag: one character made of two regional-indicator code points.
    public static let flag = "🇯🇵"

    /// "é" written as "e" and a combining acute accent: equal to the precomposed "é" as a Swift `String`, but not in
    /// its bytes or its count of code points.
    public static let combiningAccent = "e\u{301}"

    /// Arabic, written right to left.
    public static let rightToLeft = "مرحبا بالعالم"

    /// Latin and Hebrew words with digits, whose order on screen differs from their order in memory.
    public static let mixedDirection = "Hello שלום 123 world"

    /// Japanese, with characters of three bytes each in UTF-8 and no spaces between words.
    public static let withoutSpaces = "日本語の文章です"

    /// Two words with an invisible zero-width space between them.
    public static let zeroWidthSpace = "zero\u{200B}width"

    /// Text with a NUL and a bell character, which C strings and terminals treat specially.
    public static let controlCharacters = "before\u{0}after\u{7}"

    /// Text that looks like HTML, Markdown and a format string, which must be shown as it is, never interpreted.
    public static let markup = "<b>bold</b> &amp; *stars* [link](https://example.com) %@ %d {0}"

    /// Every sample above, for a parameterised test.
    public static let edgeCases = [
        empty, whitespace, joinedEmoji, flag, combiningAccent, rightToLeft, mixedDirection, withoutSpaces,
        zeroWidthSpace, controlCharacters, markup,
    ]

    /// `count` words of placeholder Latin, the same every time, for tests of long text: wrapping, truncation, limits.
    ///
    /// - Parameter count: How many words to give.
    /// - Precondition: `count` isn't negative.
    public static func words(_ count: Int) -> String {
        precondition(count >= 0, "A word count can't be negative.")
        let source = [
            "lorem", "ipsum", "dolor", "sit", "amet", "consectetur", "adipiscing", "elit", "sed", "do", "eiusmod",
            "tempor", "incididunt", "ut", "labore", "et", "dolore", "magna", "aliqua",
        ]
        return (0..<count).map { source[$0 % source.count] }.joined(separator: " ")
    }
}
