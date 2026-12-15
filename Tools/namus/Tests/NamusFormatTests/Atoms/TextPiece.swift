/// A piece of a string literal's text in one script, as a source may write it and as the canonical format writes it
/// (6.9), in a string and in a block string.
///
/// In the Swift text below, `\u{…}` is the character itself and `\\u{…}` the escape the Namus source writes. Each
/// piece starts with a character that NFC never joins to the one before it, and ends with no space and no invisible
/// character, so pieces can follow one another in any order: the canonical form of a run of pieces is their canonical
/// forms one after another, and the text keeps to the text rule (4.11.6). No piece starts with `"`, so a run of
/// quotes never crosses from one piece to the next.
struct TextPiece: Sendable {
    /// The scripts the pieces are written in.
    enum Script: Sendable {
        case latin, devanagari, tamil, arabic, hebrew, chinese, korean, japanese, emoji, escapes, interpolation
    }

    /// The piece's script.
    let script: Script
    /// The piece as the source writes it, between a literal's quotes.
    let written: String
    /// The piece as the canonical format writes it in a string.
    let canonical: String
    /// The piece as the canonical format writes it in a block string, with U+000A where it ends a line.
    let inBlock: String

    init(_ script: Script, _ written: String, _ canonical: String? = nil, block: String? = nil) {
        self.script = script
        self.written = written
        self.canonical = canonical ?? written
        inBlock = block ?? canonical ?? written
    }

    /// Whether the source writes the piece as the canonical format does, compared scalar by scalar: Swift's `==`
    /// would take two spellings that NFC makes one for the same text.
    func isCanonical(inBlock: Bool) -> Bool {
        written.unicodeScalars.elementsEqual((inBlock ? self.inBlock : canonical).unicodeScalars)
    }

    /// The pieces a string may hold, in every script.
    static let strings: [TextPiece] = latin + devanagari + tamil + arabic + hebrew + chinese + korean + japanese
        + emoji + escapes + interpolations

    /// The pieces a block string may hold.
    static let inBlocks = strings + blockOnly
    /// The pieces a string may hold that the source writes as the canonical format does.
    static let canonicalInStrings = strings.filter { $0.isCanonical(inBlock: false) }
    /// The pieces a block string may hold that the source writes as the canonical format does.
    static let canonicalInBlocks = inBlocks.filter { $0.isCanonical(inBlock: true) }

    /// The pieces only a block string may hold: they write `"` raw.
    static let blockOnly: [TextPiece] = [
        TextPiece(.escapes, #"say "hi""#),
        TextPiece(.escapes, #"a""\"b"#),
        TextPiece(.escapes, #"a"\""b"#, block: #"a""\"b"#)
    ]

    static let latin: [TextPiece] = [
        TextPiece(.latin, "Caf\u{E9} au lait"),
        TextPiece(.latin, "na\u{EF}ve"),
        TextPiece(.latin, "\u{C5}ngstr\u{F6}m"),
        TextPiece(.latin, "Stra\u{DF}e"),
        TextPiece(.latin, "Dvo\u{159}\u{E1}k"),
        TextPiece(.latin, "\u{141}\u{F3}d\u{17A}"),
        TextPiece(.latin, "50% off, today only"),
        TextPiece(.latin, "a}b"),
        TextPiece(.latin, #"caf\u{E9}"#, "caf\u{E9}"),
        TextPiece(.latin, #"caf\u{e9}"#, "caf\u{E9}"),
        TextPiece(.latin, "cafe\u{301}", "caf\u{E9}"),
        TextPiece(.latin, #"cafe\u{301}"#, "caf\u{E9}"),
        TextPiece(.latin, "\u{212B}ngstr\u{F6}m", "\u{C5}ngstr\u{F6}m"),
        TextPiece(.latin, "A\u{30A}rhus", "\u{C5}rhus"),
        TextPiece(.latin, #"\u{41}BC"#, "ABC"),
        TextPiece(.latin, #"one\u{20}two"#, "one two")
    ]

    static let devanagari: [TextPiece] = [
        TextPiece(.devanagari, "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947}"),
        TextPiece(.devanagari, "\u{939}\u{93F}\u{928}\u{94D}\u{926}\u{940}"),
        TextPiece(.devanagari, "\u{915}\u{94D}\u{200D}\u{937}"),
        TextPiece(.devanagari, "\u{915}\u{94D}\u{200C}\u{937}"),
        TextPiece(.devanagari, "\u{91C}\u{93C}\u{930}\u{93E}"),
        TextPiece(.devanagari, "\u{938}\u{94D}\u{935}\u{93E}\u{917}\u{924} \u{939}\u{948}"),
        TextPiece(.devanagari, "\u{915}\u{94D}\\u{200d}\u{937}"),
        TextPiece(.devanagari, "\u{958}\u{932}\u{92E}", "\u{915}\u{93C}\u{932}\u{92E}"),
        TextPiece(
            .devanagari, "\\u{928}\\u{92E}\u{938}\u{94D}\u{924}\u{947}", "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947}"),
        TextPiece(.devanagari, "\u{915}\u{94D}\\u{200D}\u{937}", "\u{915}\u{94D}\\u{200d}\u{937}"),
        TextPiece(.devanagari, "\u{915}\u{94D}\\u{0200d}\u{937}", "\u{915}\u{94D}\\u{200d}\u{937}")
    ]

    static let tamil: [TextPiece] = [
        TextPiece(.tamil, "\u{BB5}\u{BA3}\u{B95}\u{BCD}\u{B95}\u{BAE}\u{BCD}"),
        TextPiece(.tamil, "\u{BA4}\u{BAE}\u{BBF}\u{BB4}\u{BCD}"),
        TextPiece(.tamil, "\u{B95}\u{BCA}\u{B9F}\u{BBF}"),
        TextPiece(.tamil, "\u{B95}\u{BC6}\u{BBE}\u{B9F}\u{BBF}", "\u{B95}\u{BCA}\u{B9F}\u{BBF}"),
        TextPiece(.tamil, "\\u{BA4}\u{BAE}\u{BBF}\u{BB4}\u{BCD}", "\u{BA4}\u{BAE}\u{BBF}\u{BB4}\u{BCD}")
    ]

    static let arabic: [TextPiece] = [
        TextPiece(.arabic, "\u{645}\u{631}\u{62D}\u{628}\u{627}"),
        TextPiece(.arabic, "\u{627}\u{644}\u{633}\u{644}\u{627}\u{645} \u{639}\u{644}\u{64A}\u{643}\u{645}"),
        TextPiece(.arabic, "\u{634}\u{64F}\u{643}\u{652}\u{631}\u{64B}\u{627}"),
        TextPiece(.arabic, "\u{645}\u{64F}\u{62F}\u{64E}\u{651}\u{629}"),
        TextPiece(.arabic, "\u{639}\u{631}\u{628}\u{64A}\\u{61c}"),
        TextPiece(.arabic, "\u{645}\u{64F}\u{62F}\u{651}\u{64E}\u{629}", "\u{645}\u{64F}\u{62F}\u{64E}\u{651}\u{629}"),
        TextPiece(.arabic, "\u{639}\u{631}\u{628}\u{64A}\\u{061C}", "\u{639}\u{631}\u{628}\u{64A}\\u{61c}")
    ]

    static let hebrew: [TextPiece] = [
        TextPiece(.hebrew, "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"),
        TextPiece(.hebrew, "\u{5EA}\u{5D5}\u{5D3}\u{5D4} \u{5E8}\u{5D1}\u{5D4}"),
        TextPiece(.hebrew, "\u{5E2}\u{5B4}\u{5D1}\u{5B0}\u{5E8}\u{5B4}\u{5D9}\u{5EA}"),
        TextPiece(.hebrew, "\u{5E9}\u{5BC}\u{5C1}\u{5D1}\u{5EA}"),
        TextPiece(.hebrew, "\u{5E9}\u{5DC}\u{5D5}\u{5DD}\\u{200f}"),
        TextPiece(.hebrew, "\u{5E9}\u{5C1}\u{5BC}\u{5D1}\u{5EA}", "\u{5E9}\u{5BC}\u{5C1}\u{5D1}\u{5EA}"),
        TextPiece(.hebrew, "\u{FB2A}\u{5DC}\u{5D5}\u{5DD}", "\u{5E9}\u{5C1}\u{5DC}\u{5D5}\u{5DD}"),
        TextPiece(.hebrew, "\u{5E9}\u{5DC}\u{5D5}\u{5DD}\\u{200F}", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}\\u{200f}")
    ]

    static let chinese: [TextPiece] = [
        TextPiece(.chinese, "\u{4F60}\u{597D}"),
        TextPiece(.chinese, "\u{4E2D}\u{6587}"),
        TextPiece(.chinese, "\u{6B22}\u{8FCE}\u{5149}\u{4E34}"),
        TextPiece(.chinese, "\u{F900}\u{6709}\u{6B64}\u{7406}", "\u{8C48}\u{6709}\u{6B64}\u{7406}"),
        TextPiece(.chinese, #"\u{4F60}\u{597D}"#, "\u{4F60}\u{597D}")
    ]

    static let korean: [TextPiece] = [
        TextPiece(.korean, "\u{D55C}\u{AD6D}\u{C5B4}"),
        TextPiece(.korean, "\u{1100}\u{1161}\u{11A8}", "\u{AC01}")
    ]

    static let japanese: [TextPiece] = [
        TextPiece(.japanese, "\u{3053}\u{3093}\u{306B}\u{3061}\u{306F}"),
        TextPiece(.japanese, "\u{304B}\u{3099}\u{304F}", "\u{304C}\u{304F}")
    ]

    static let emoji: [TextPiece] = [
        TextPiece(.emoji, "\u{1F44D}"),
        TextPiece(.emoji, "\u{1F44D}\u{1F3FD}"),
        TextPiece(.emoji, "\u{1F469}\u{200D}\u{1F4BB}"),
        TextPiece(.emoji, "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}"),
        TextPiece(.emoji, "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}"),
        TextPiece(.emoji, "\u{2764}\u{FE0F}"),
        TextPiece(.emoji, "1\u{FE0F}\u{20E3}"),
        TextPiece(.emoji, "\u{1F1EF}\u{1F1F5}"),
        TextPiece(.emoji, "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"),
        TextPiece(.emoji, "\u{2764}\\u{fe0f}"),
        TextPiece(.emoji, "\u{1F469}\\u{200d}\u{1F4BB}"),
        TextPiece(.emoji, "\u{1F3F4}\\u{e0067}\\u{e0062}\\u{e0077}\\u{e006c}\\u{e0073}\\u{e007f}"),
        TextPiece(.emoji, #"\u{1F44D}"#, "\u{1F44D}"),
        TextPiece(.emoji, #"\u{1f469}\u{200d}\u{1f4bb}"#, "\u{1F469}\\u{200d}\u{1F4BB}"),
        TextPiece(.emoji, "\u{2764}\\u{FE0F}", "\u{2764}\\u{fe0f}"),
        TextPiece(.emoji, "1\\u{FE0F}\u{20E3}", "1\\u{fe0f}\u{20E3}"),
        TextPiece(
            .emoji, "\u{1F3F4}\\u{E0067}\\u{E0062}\\u{E0065}\\u{E006E}\\u{E0067}\\u{E007F}",
            "\u{1F3F4}\\u{e0067}\\u{e0062}\\u{e0065}\\u{e006e}\\u{e0067}\\u{e007f}")
    ]

    static let escapes: [TextPiece] = [
        TextPiece(.escapes, #"say \"hi\""#, block: #"say "hi""#),
        TextPiece(.escapes, #"a\"\"\"b"#, block: #"a""\"b"#),
        TextPiece(.escapes, #"C:\\files"#),
        TextPiece(.escapes, #"\{not a path}"#),
        TextPiece(.escapes, #"first\nsecond"#, block: "first\nsecond"),
        TextPiece(.escapes, #"name\tvalue"#),
        TextPiece(.escapes, #"end\u{d}"#),
        TextPiece(.escapes, #"left\u{200e}"#),
        TextPiece(.escapes, #"say \u{22}hi\u{22}"#, #"say \"hi\""#, block: #"say "hi""#),
        TextPiece(.escapes, #"C:\u{5C}files"#, #"C:\\files"#),
        TextPiece(.escapes, #"\u{7B}not a path}"#, #"\{not a path}"#),
        TextPiece(.escapes, #"first\u{A}second"#, #"first\nsecond"#, block: "first\nsecond"),
        TextPiece(.escapes, #"name\u{9}value"#, #"name\tvalue"#),
        TextPiece(.escapes, #"end\u{D}"#, #"end\u{d}"#),
        TextPiece(.escapes, #"end\u{000d}"#, #"end\u{d}"#),
        TextPiece(.escapes, #"left\u{200E}"#, #"left\u{200e}"#),
        TextPiece(.escapes, #"open\u{7d}"#, "open}")
    ]

    static let interpolations: [TextPiece] = [
        TextPiece(.interpolation, "{count}"),
        TextPiece(.interpolation, "{trip.name}"),
        TextPiece(.interpolation, "{rows[0].title}"),
        TextPiece(.interpolation, "{lines[12]}")
    ]

    /// Texts of comments in many scripts, as a source may write them and as the canonical format writes them, in NFC
    /// (6.9). A comment holds no invisible character (4.3), and none starts with `/`, which would make it a doc
    /// comment.
    static let comments: [TextPiece] = [
        TextPiece(.latin, ""),
        TextPiece(.latin, "note"),
        TextPiece(.latin, "Check the totals before saving."),
        TextPiece(.latin, "a // b"),
        TextPiece(.latin, "caf\u{E9}"),
        TextPiece(.latin, "cafe\u{301}", "caf\u{E9}"),
        TextPiece(.devanagari, "\u{928}\u{92E}\u{938}\u{94D}\u{924}\u{947} \u{926}\u{941}\u{928}\u{93F}\u{92F}\u{93E}"),
        TextPiece(.devanagari, "\u{958}\u{932}\u{92E}", "\u{915}\u{93C}\u{932}\u{92E}"),
        TextPiece(.tamil, "\u{BB5}\u{BA3}\u{B95}\u{BCD}\u{B95}\u{BAE}\u{BCD}"),
        TextPiece(.tamil, "\u{B95}\u{BC6}\u{BBE}\u{B9F}\u{BBF}", "\u{B95}\u{BCA}\u{B9F}\u{BBF}"),
        TextPiece(.arabic, "\u{645}\u{631}\u{62D}\u{628}\u{627}"),
        TextPiece(.arabic, "\u{645}\u{64F}\u{62F}\u{651}\u{64E}\u{629}", "\u{645}\u{64F}\u{62F}\u{64E}\u{651}\u{629}"),
        TextPiece(.hebrew, "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"),
        TextPiece(.hebrew, "\u{FB2A}\u{5DC}\u{5D5}\u{5DD}", "\u{5E9}\u{5C1}\u{5DC}\u{5D5}\u{5DD}"),
        TextPiece(.chinese, "\u{4F60}\u{597D}"),
        TextPiece(.chinese, "\u{F900}\u{6709}\u{6B64}\u{7406}", "\u{8C48}\u{6709}\u{6B64}\u{7406}"),
        TextPiece(.korean, "\u{1100}\u{1161}\u{11A8}", "\u{AC01}"),
        TextPiece(.emoji, "\u{1F44D} looks right")
    ]
}
