import Foundation
import NamusKitCore

/// Finds what an app screens text for, and where each is in the text: contact details (numbers, links, email
/// addresses), listed words, numbers that pass a checksum (an identity or a card number, say) and names only an
/// operator may use.
///
/// A screen is its ``detectors`` and the named ``lists`` they read. It's read from and written to one strict JSON
/// document, the text screen format (see <doc:TextScreenFormat>), which a server can read too, so a phone and a relay
/// find the same things in the same text:
///
/// ```swift
/// let screen = try TextScreen(document: data)
/// for finding in screen.findings(in: draft) {
///     highlight(draft[finding.range], as: finding.class)
/// }
/// ```
///
/// Text is matched as NamusKitCore's fold reads it, ignoring case, accents, width and invisible formatting, so a word
/// matches however a keyboard typed it, and digits count in any script. A finding's range is in the text as it was
/// given.
///
/// The screen only finds things: what an app does next, such as a warning before a message is sent or a hint on a
/// form, is the app's. Pure value code: it doesn't log.
public struct TextScreen: Sendable {
    /// The detectors, in the order their findings are listed when they start at one place.
    public let detectors: [Detector]
    /// The lists the detectors read, by name.
    public let lists: [String: [Entry]]
    /// How much of a text the screen reads, and how many findings it gives.
    public let limits: Limits
    /// The detectors made ready to match, in the order of ``detectors``.
    let matchers: [Matcher]

    /// A screen of `detectors`, reading `lists`, within `limits`.
    ///
    /// The screen is checked as its document would be: a detector, a list or a limit the format refuses throws the
    /// problem with the JSON path it would have in the screen's document.
    ///
    /// - Parameters:
    ///   - detectors: The detectors, each with its own ID.
    ///   - lists: The lists the detectors name, by name; none by default.
    ///   - limits: How much of a text the screen reads, and how many findings it gives; the format's defaults by
    ///     default.
    /// - Throws: ``DocumentError`` with the path of the first problem.
    public init(
        detectors: [Detector],
        lists: [String: [Entry]] = [:],
        limits: Limits = Limits()
    ) throws(DocumentError) {
        self.detectors = detectors
        self.lists = lists
        self.limits = limits
        matchers = try Matcher.make(detectors: detectors, lists: lists, limits: limits)
    }

    /// What the detectors find in `text`, in the order the findings start, those starting at one place in the order
    /// of their detectors, then shortest first, then by class.
    ///
    /// The screen reads `text` up to ``Limits/maximumLength`` characters and gives at most
    /// ``Limits/maximumFindings``, the first in that order. It reads each character a number of times that doesn't
    /// grow with the text, so screening takes time in proportion to the length it reads.
    ///
    /// - Parameter text: The text, as a person gave it.
    public func findings(in text: String) -> [Finding] {
        var steps = 0
        return findings(in: text, steps: &steps)
    }

    /// What the detectors find in `text`, as ``findings(in:)`` gives them, adding to `steps` how many steps the screen
    /// took: one for each character of the text it folded and each folded character it made, and one each time a
    /// detector read a folded character, what it is, the character it came from, or a word. A test bounds the work
    /// a text takes with it, as a count rather than a time.
    ///
    /// - Parameters:
    ///   - text: The text, as a person gave it.
    ///   - steps: The count the screen's steps are added to.
    package func findings(in text: String, steps: inout Int) -> [Finding] {
        let counter = StepCounter()
        defer { steps += counter.count }
        let screened = ScreenedText(text.prefix(limits.maximumLength), steps: counter)
        var spans: [(span: ScreenedText.Span, detector: Int)] = []
        for (index, matcher) in matchers.enumerated() {
            for span in matcher.spans(in: screened) {
                spans.append((span, index))
            }
        }
        spans.sort { lhs, rhs in
            (lhs.span.range.lowerBound, lhs.detector, lhs.span.range.upperBound, lhs.span.class)
                < (rhs.span.range.lowerBound, rhs.detector, rhs.span.range.upperBound, rhs.span.class)
        }
        var findings: [Finding] = []
        var previous: (span: ScreenedText.Span, detector: Int)?
        for found in spans {
            guard findings.count < limits.maximumFindings else { break }
            if let previous, previous.detector == found.detector, previous.span == found.span {
                continue
            }
            findings.append(Finding(
                detectorID: detectors[found.detector].id,
                class: found.span.class,
                range: screened.source(of: found.span.range)
            ))
            previous = found
        }
        return findings
    }
}

extension TextScreen {
    /// A screen for contact details, the same in every country: runs of 8 digits or more in any script, with at most
    /// one character between two digits (so a bracket and a space together, as in "(1234) 5678", end a run), links
    /// with an `http` or `https` scheme and bare domains ending in `com`, `net` or `org`, and email addresses, each of
    /// class `contact`.
    ///
    /// It knows no country's numbers or endings, nor any language's spelled-out forms: an app that screens for its
    /// own writes them in its document, or adds detectors to these:
    ///
    /// ```swift
    /// let screen = try TextScreen(
    ///     detectors: TextScreen.contactDetails.detectors + [mobileNumbers],
    ///     lists: TextScreen.contactDetails.lists
    /// )
    /// ```
    public static let contactDetails: TextScreen = {
        do {
            return try TextScreen(
                detectors: [
                    .digits(id: "number", class: "contact"),
                    .links(id: "links", class: "contact", schemes: ["http", "https"], tlds: ["tlds"]),
                    .email(id: "email", class: "contact")
                ],
                lists: ["tlds": ["com", "net", "org"]]
            )
        } catch {
            preconditionFailure("The contact details screen holds only what the format allows")
        }
    }()
}

extension TextScreen: Hashable {
    /// Whether two screens hold the same detectors, lists and limits.
    public static func == (lhs: TextScreen, rhs: TextScreen) -> Bool {
        lhs.detectors == rhs.detectors && lhs.lists == rhs.lists && lhs.limits == rhs.limits
    }

    /// Hashes the screen's detectors, lists and limits.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(detectors)
        hasher.combine(lists)
        hasher.combine(limits)
    }
}

extension TextScreen {
    /// How much of a text a screen reads, and how many findings it gives, so a long text or one full of matches takes
    /// bounded work: a server screening every message it takes can't be held up by one.
    ///
    /// An app or a server that takes texts longer than ``maximumLength`` limits its fields to it, or gives the screen
    /// a document whose limit is longer: what's past the limit isn't screened.
    public struct Limits: Sendable, Hashable {
        /// The most characters of a text the screen reads, counted as a person sees them, from 1 to 1,000,000;
        /// 20,000 by default. The rest isn't read.
        public var maximumLength: Int
        /// The most findings the screen gives for a text, from 1 to 10,000; 100 by default. They're the first, in the
        /// order ``TextScreen/findings(in:)`` gives them.
        public var maximumFindings: Int

        /// Limits.
        ///
        /// - Parameters:
        ///   - maximumLength: The most characters read; 20,000 by default.
        ///   - maximumFindings: The most findings given; 100 by default.
        public init(maximumLength: Int = 20_000, maximumFindings: Int = 100) {
            self.maximumLength = maximumLength
            self.maximumFindings = maximumFindings
        }
    }

    /// Something a detector found: which detector, its class, and where it is in the text.
    public struct Finding: Sendable, Hashable {
        /// The ID of the detector that found it.
        public let detectorID: String
        /// What it is, as the detector or the list entry that found it names it, such as `contact`.
        public let `class`: String
        /// Where it is in the text the screen was given.
        public let range: Range<String.Index>
    }

    /// One entry of a list: a word, a phrase, a number word, a TLD or a host, with what the detectors reading it need.
    ///
    /// Which of its parts an entry may have depends on the detectors that read its list (see <doc:TextScreenFormat>):
    /// a number word or a multiplier has a ``value``, a word may have a ``class`` and a ``mode``, and every other entry
    /// is its ``text`` alone.
    public struct Entry: Sendable, Hashable, ExpressibleByStringLiteral {
        /// The entry's text, matched as the fold reads it.
        public var text: String
        /// For a number word, the digit it stands for; for a multiplier, how many times it repeats the digit after it.
        public var value: Int?
        /// For a word, its class, when it isn't its detector's.
        public var `class`: String?
        /// For a word, how it matches; ``WordMode/token`` when nil.
        public var mode: WordMode?

        /// An entry.
        ///
        /// - Parameters:
        ///   - text: The text.
        ///   - value: A number word's digit or a multiplier's count; nil for any other entry.
        ///   - class: A word's class, when it isn't its detector's; nil by default.
        ///   - mode: How a word matches; nil, a token, by default.
        public init(_ text: String, value: Int? = nil, class: String? = nil, mode: WordMode? = nil) {
            self.text = text
            self.value = value
            self.class = `class`
            self.mode = mode
        }

        /// An entry that's its text alone.
        public init(stringLiteral text: String) {
            self.init(text)
        }
    }

    /// How a listed word matches the words of a text, each folded.
    public enum WordMode: String, Sendable, Hashable, CaseIterable {
        /// The entry is one word, matching a whole word.
        case token
        /// The entry's words match whole words in the same order, with only spaces, punctuation or symbols
        /// between them.
        case phrase
        /// The entry is one word, matching every word it starts, as a stem matches its inflections.
        case prefix
        /// The entry is one word, matching a word with the same skeleton: each run of a repeated letter written
        /// once, so "sweeet" matches "sweet" and "swet".
        case skeleton
    }
}

/// A text as a screen's detectors read it: its characters folded as NamusKitCore's fold folds them, each knowing
/// the character of the text it came from, and its words.
struct ScreenedText {
    /// What a folded character is to the detectors.
    enum Role: Equatable {
        /// A digit in any script, with its value.
        case digit(Int)
        /// A letter, a mark or a number that isn't a digit: part of a word.
        case letter
        /// A space, punctuation, a symbol such as an emoji, or a control character: between words.
        case separator
    }

    /// A stretch of folded characters a detector found, and its class.
    struct Span: Hashable {
        var range: Range<Int>
        var `class`: String
    }

    /// A run of letters and digits, folded.
    struct Word {
        var range: Range<Int>
        var text: String
    }

    /// The folded characters.
    let characters: CountedArray<Character>
    /// What each folded character is.
    let roles: CountedArray<Role>
    /// For each folded character, the index of the text's character it came from.
    let pieces: CountedArray<Int>
    /// The words, in order.
    let words: CountedArray<Word>
    /// Where each of the text's characters is in the text.
    private let sources: [Range<String.Index>]
    /// For each folded character that starts a word, the word's index.
    private let wordStarts: [Int: Int]

    /// `text` read for screening, counting its steps in `steps`: one for each of its characters, and one for each
    /// folded character, as it's folded, then one for each read the detectors make.
    ///
    /// - Parameters:
    ///   - text: The text, or the part of it that's read: the ranges of what's found are in the text it's part of.
    ///   - steps: Where the steps are counted; a count of its own by default.
    init(_ text: Substring, steps: StepCounter = StepCounter()) {
        var characters: [Character] = []
        var pieces: [Int] = []
        var sources: [Range<String.Index>] = []
        for (index, piece) in TextFolding.pieces(of: text, locale: nil).enumerated() {
            sources.append(piece.source)
            for character in piece.folded {
                characters.append(character)
                pieces.append(index)
            }
        }
        steps.count += sources.count + characters.count
        let roles = characters.map(Self.role(of:))
        var words: [Word] = []
        var wordStarts: [Int: Int] = [:]
        var start: Int?
        for index in 0...roles.count {
            if index < roles.count, roles[index] != .separator {
                if start == nil {
                    start = index
                }
            } else if let wordStart = start {
                wordStarts[wordStart] = words.count
                words.append(Word(range: wordStart..<index, text: String(characters[wordStart..<index])))
                start = nil
            }
        }
        self.characters = CountedArray(characters, steps: steps)
        self.roles = CountedArray(roles, steps: steps)
        self.pieces = CountedArray(pieces, steps: steps)
        self.sources = sources
        self.words = CountedArray(words, steps: steps)
        self.wordStarts = wordStarts
    }

    /// How many folded characters there are.
    var count: Int { characters.count }

    /// The word that starts at the folded character at `index`, if one does.
    func word(startingAt index: Int) -> Word? {
        wordStarts[index].map { words[$0] }
    }

    /// Where the folded characters in `range` came from in the text.
    func source(of range: Range<Int>) -> Range<String.Index> {
        sources[pieces[range.lowerBound]].lowerBound..<sources[pieces[range.upperBound - 1]].upperBound
    }

    /// Whether the folded character at `index` may be in a host's label: a letter, a digit or a hyphen.
    func isLabel(_ index: Int) -> Bool {
        roles[index] != .separator || characters[index] == "-"
    }

    /// The labels of the host starting at `index`: runs of letters, digits and hyphens, joined by single dots.
    func hostLabels(at index: Int) -> [Range<Int>] {
        var labels: [Range<Int>] = []
        var position = index
        while position < count, isLabel(position) {
            let start = position
            while position < count, isLabel(position) {
                position += 1
            }
            labels.append(start..<position)
            guard position + 1 < count, characters[position] == ".", isLabel(position + 1) else { break }
            position += 1
        }
        return labels
    }

    /// What a folded character is: a digit when it has a whole value from 0 to 9, part of a word when it's a
    /// letter, a mark or another number, and a separator otherwise.
    static func role(of character: Character) -> Role {
        if let value = character.wholeNumberValue, (0...9).contains(value) {
            return .digit(value)
        }
        switch character.unicodeScalars.first?.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark,
             .decimalNumber, .letterNumber, .otherNumber:
            return .letter
        default:
            return .separator
        }
    }

    /// The folded words of `text`, as a list entry is matched.
    static func words(of text: String) -> [String] {
        ScreenedText(text[...]).words.map(\.text)
    }
}

/// The steps a screen takes over one text, counted as it reads the text: one count that every part of the reading
/// adds to, so a test can bound the work as a count.
final class StepCounter {
    /// The steps so far.
    var count = 0
}

/// An array whose every read of an element is a step, counted in its step counter, so every detector's reading of a
/// text is counted, however it walks the text.
struct CountedArray<Element>: RandomAccessCollection {
    private let elements: [Element]
    private let steps: StepCounter

    init(_ elements: [Element], steps: StepCounter) {
        self.elements = elements
        self.steps = steps
    }

    var startIndex: Int { elements.startIndex }
    var endIndex: Int { elements.endIndex }

    subscript(position: Int) -> Element {
        steps.count += 1
        return elements[position]
    }
}
