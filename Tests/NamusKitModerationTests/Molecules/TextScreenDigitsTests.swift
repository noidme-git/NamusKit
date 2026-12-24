import Foundation
import NamusKitModeration
import Testing

/// The digits detectors: runs of digits in any script, with separators and emoji between them, number words and
/// multipliers from the lists, prefixes and leading digits, and numbers that must pass a checksum.
struct TextScreenDigitsTests {
    static let number = TextScreen.Detector.digits(id: "number", class: "contact", minRun: 8, maxGap: 1)

    // MARK: Scripts

    @Test("Digits count in any script, mixed too", arguments: [
        "12345678",
        "\u{0967}\u{0968}\u{0969}\u{096A}\u{096B}\u{096C}\u{096D}\u{096E}",
        "\u{0BE7}\u{0BE8}\u{0BE9}\u{0BEA}5678",
        "\u{FF11}\u{FF12}\u{FF13}\u{FF14}\u{2464}\u{2465}\u{2466}\u{2467}",
        "\u{2776}\u{2777}\u{2778}\u{2779}\u{1D7DD}\u{1D7DE}\u{1D7DF}\u{1D7E0}",
        "1\u{FE0F}\u{20E3}2\u{FE0F}\u{20E3}345678"
    ])
    func anyScript(_ digits: String) throws {
        let screen = try TextScreen(detectors: [Self.number])
        #expect(screen.found(in: "call \(digits) now") == [Found("number", "contact", digits)])
    }

    @Test("A run shorter than minRun isn't found, in any script", arguments: [
        "1234567", "\u{0967}\u{0968}\u{0969}\u{096A}\u{096B}\u{096C}\u{096D}", "123 4567"
    ])
    func shortRun(_ digits: String) throws {
        let screen = try TextScreen(detectors: [Self.number])
        #expect(screen.found(in: "call \(digits) now").isEmpty)
    }

    // MARK: Separators

    /// Each text, and the run found in it: from its first digit to its last.
    @Test("Up to maxGap separators may sit between digits: spaces, dots, dashes, brackets and emoji", arguments: [
        ("1234 5678", "1234 5678"), ("12.34.56.78", "12.34.56.78"), ("1-2-3-4-5-6-7-8", "1-2-3-4-5-6-7-8"),
        ("(1234)5678", "1234)5678"), ("1\u{1F642}2\u{1F642}3\u{1F642}45678", "1\u{1F642}2\u{1F642}3\u{1F642}45678"),
        ("1\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}2345678", "1\u{1F469}\u{200D}\u{1F469}\u{200D}\u{1F467}2345678"),
        ("1\u{1F1EE}\u{1F1F3}2345678", "1\u{1F1EE}\u{1F1F3}2345678"),
        ("1\u{200D}2\u{200B}345678", "1\u{200D}2\u{200B}345678")
    ])
    func separators(_ text: String, _ run: String) throws {
        let screen = try TextScreen(detectors: [Self.number])
        #expect(screen.found(in: "call \(text) now") == [Found("number", "contact", run)])
    }

    @Test("More separators than maxGap end a run")
    func gapEndsARun() throws {
        let screen = try TextScreen(detectors: [Self.number])
        #expect(screen.found(in: "1234 - 5678").isEmpty)
        let wider = try TextScreen(detectors: [.digits(id: "number", class: "contact", minRun: 8, maxGap: 3)])
        #expect(wider.found(in: "1234 - 5678") == [Found("number", "contact", "1234 - 5678")])
    }

    @Test("A letter ends a run, and digits beside letters still count")
    func lettersEndARun() throws {
        let screen = try TextScreen(detectors: [Self.number])
        #expect(screen.found(in: "1234a5678").isEmpty)
        #expect(screen.found(in: "id12345678x") == [Found("number", "contact", "12345678")])
    }

    // MARK: Number words

    static let wordsScreen = TextScreen.Detector.digits(
        id: "number", class: "contact", minRun: 8, maxGap: 1, numberWords: ["numbers.en", "numbers.hi"],
        multipliers: ["multipliers.en"]
    )
    static let lists: [String: [TextScreen.Entry]] = [
        "numbers.en": (0...9).map { TextScreen.Entry(Self.englishDigits[$0], value: $0) },
        "numbers.hi": [TextScreen.Entry("\u{0928}\u{094C}", value: 9), TextScreen.Entry("\u{090F}\u{0915}", value: 1)],
        "multipliers.en": [TextScreen.Entry("double", value: 2), TextScreen.Entry("triple", value: 3)]
    ]
    static let englishDigits = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    @Test("Number words from the lists count as digits, beside digits too")
    func numberWords() throws {
        let screen = try TextScreen(detectors: [Self.wordsScreen], lists: Self.lists)
        #expect(screen.found(in: "Nine eight 7 6 five 4 three two!") == [
            Found("number", "contact", "Nine eight 7 6 five 4 three two")
        ])
        #expect(screen.found(in: "\u{0928}\u{094C} \u{090F}\u{0915} 234567") == [
            Found("number", "contact", "\u{0928}\u{094C} \u{090F}\u{0915} 234567")
        ])
        #expect(screen.found(in: "nineteen 1234567").isEmpty, "a number word must be a whole word")
    }

    @Test("A multiplier repeats the digit after it")
    func multipliers() throws {
        let screen = try TextScreen(detectors: [Self.wordsScreen], lists: Self.lists)
        #expect(screen.found(in: "double nine 123 triple 4") == [
            Found("number", "contact", "double nine 123 triple 4")
        ])
        #expect(screen.found(in: "double 123456").isEmpty, "two and five digits: seven")
        #expect(screen.found(in: "double trouble 12345678") == [Found("number", "contact", "12345678")])
    }

    // MARK: Prefixes and leading digits

    @Test("Leading digits limit how a number starts, after an optional prefix")
    func prefixesAndLeadingDigits() throws {
        let screen = try TextScreen(detectors: [
            .digits(id: "mobile", class: "contact", minRun: 10, maxGap: 1, prefixes: ["0", "44"], leading: [7])
        ])
        #expect(screen.found(in: "7123 456789") == [Found("mobile", "contact", "7123 456789")])
        #expect(screen.found(in: "+44 7123 456789") == [Found("mobile", "contact", "44 7123 456789")])
        #expect(screen.found(in: "07123 456789") == [Found("mobile", "contact", "07123 456789")])
        #expect(screen.found(in: "1123 456789").isEmpty, "a leading digit not on the list")
        #expect(screen.found(in: "+44 1123 456789").isEmpty, "the prefix, then a leading digit not on the list")
        #expect(screen.found(in: "+44 7123 4567").isEmpty, "too few digits after the prefix")
    }

    // MARK: Checked numbers

    @Test("A Verhoeff number is found only when its check digit is right, and only at its length")
    func verhoeff() throws {
        let screen = try TextScreen(detectors: [
            .checkedNumber(id: "identity", class: "identity-number", length: 12, checksum: .verhoeff)
        ])
        #expect(screen.found(in: "id 3141 5926 5351") == [Found("identity", "identity-number", "3141 5926 5351")])
        #expect(screen.found(in: "id 3141 5926 5353").isEmpty, "a wrong check digit")
        #expect(screen.found(in: "id 3145 1926 5351").isEmpty, "two digits swapped")
        #expect(screen.found(in: "id 2363").isEmpty, "a valid number of another length")
        #expect(screen.found(in: "id 3141 5926 5351 1").isEmpty, "a longer run")
    }

    /// The fifth digit from the right reads by the fifth of Verhoeff's eight permutations, the first applied four
    /// times. 3141 5926 5351 has a 6 there, where that permutation and one with its 6 and 8 swapped differ, so it
    /// passes the standard check, as a relay's detector finds it, and 3141 5926 5352 passes only the swapped one.
    @Test("Verhoeff's check reads every place by its standard permutation")
    func verhoeffPermutations() throws {
        let screen = try TextScreen(detectors: [
            .checkedNumber(id: "identity", class: "identity-number", length: 12, checksum: .verhoeff)
        ])
        #expect(screen.found(in: "3141 5926 5351") == [Found("identity", "identity-number", "3141 5926 5351")])
        #expect(screen.found(in: "3141 5926 5352").isEmpty, "the check digit of a permutation with two entries swapped")
    }

    @Test("A Luhn number is found only when its check digit is right")
    func luhn() throws {
        let screen = try TextScreen(detectors: [
            .checkedNumber(id: "card", class: "payment-card", length: 16, checksum: .luhn),
            .checkedNumber(id: "short", class: "account", length: 11, checksum: .luhn, maxGap: 0)
        ])
        #expect(screen.found(in: "4111 1111 1111 1111") == [Found("card", "payment-card", "4111 1111 1111 1111")])
        #expect(screen.found(in: "4111-1111-1111-1112").isEmpty)
        #expect(screen.found(in: "79927398713") == [Found("short", "account", "79927398713")])
        #expect(screen.found(in: "79927398710").isEmpty)
        #expect(screen.found(in: "7992739 8713").isEmpty, "a separator where maxGap is 0")
    }
}
