import Foundation

extension TextScreen {
    /// One thing a screen looks for, such as numbers, links or listed words, with its ID and the class of what it
    /// finds. Each kind reads the text as <doc:TextScreenFormat> defines it.
    public struct Detector: Sendable, Hashable, Identifiable {
        /// The detector's ID, once in its screen, named in each of its findings.
        public let id: String
        /// The class of what it finds, such as `contact`; a listed word may name its own.
        public let `class`: String
        /// What it looks for, and how.
        let kind: DetectorKind

        /// Finds runs of digits in any script, such as phone numbers, with separators or emoji between the digits.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds.
        ///   - minRun: How many digits a run needs, from 1 to 64; 8 by default.
        ///   - maxGap: How many characters, each a space, punctuation or a symbol such as an emoji, may sit between
        ///     two digits, from 0 to 16; 1 by default.
        ///   - numberWords: Lists of number words, each with the digit it stands for, that count as digits.
        ///   - multipliers: Lists of words, such as "double", that repeat the digit after them.
        ///   - prefixes: Digits a number may start with before its leading digit, such as a country's code.
        ///   - leading: The digits a number may start with, after an optional prefix; any when empty.
        public static func digits(
            id: String,
            class: String,
            minRun: Int = 8,
            maxGap: Int = 1,
            numberWords: [String] = [],
            multipliers: [String] = [],
            prefixes: [String] = [],
            leading: [Int] = []
        ) -> Detector {
            Detector(id: id, class: `class`, kind: .digits(DigitsSettings(
                minRun: minRun, maxGap: maxGap, numberWords: numberWords, multipliers: multipliers,
                prefixes: prefixes, leading: leading
            )))
        }

        /// Finds numbers of one length that pass a checksum, such as an identity or a card number.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds.
        ///   - length: How many digits the number has, from 2 to 64.
        ///   - checksum: The check its digits pass.
        ///   - maxGap: How many characters, each a space, punctuation or a symbol, may sit between two digits, from 0
        ///     to 16; 1 by default.
        public static func checkedNumber(
            id: String,
            class: String,
            length: Int,
            checksum: Checksum,
            maxGap: Int = 1
        ) -> Detector {
            Detector(id: id, class: `class`, kind: .checkedNumber(length: length, checksum: checksum, maxGap: maxGap))
        }

        /// Finds links: with a listed scheme, bare domains ending on a TLD list, endings spelled out, and listed hosts.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds.
        ///   - schemes: The schemes a link may start with, such as `https`.
        ///   - tlds: Lists of the endings, such as `com`, a bare domain is found by.
        ///   - spelledForms: Lists of endings spelled out, such as "dot com", found with the word before them.
        ///   - hosts: Lists of hosts found whatever their ending, such as messaging and short-link hosts.
        ///   - allowedHosts: Hosts not found with or without a scheme, nor the hosts under them, such as the app's
        ///     own; a spelled-out ending isn't checked against them.
        public static func links(
            id: String,
            class: String,
            schemes: [String] = [],
            tlds: [String] = [],
            spelledForms: [String] = [],
            hosts: [String] = [],
            allowedHosts: [String] = []
        ) -> Detector {
            Detector(id: id, class: `class`, kind: .links(LinksSettings(
                schemes: schemes, tlds: tlds, spelledForms: spelledForms, hosts: hosts, allowedHosts: allowedHosts
            )))
        }

        /// Finds email addresses, and addresses with their at sign spelled out from lists.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds.
        ///   - spelledForms: Lists of the ways the at sign is spelled out, such as "at" or "(at)", each found with at
        ///     least one character that can't be in an address, such as a space, a bracket, other punctuation or a
        ///     symbol, between it and the name, and between it and the domain.
        public static func email(id: String, class: String, spelledForms: [String] = []) -> Detector {
            Detector(id: id, class: `class`, kind: .email(spelledForms: spelledForms))
        }

        /// Finds the words of lists, each by its mode, with its own class or the detector's.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds, for the entries that don't name their own.
        ///   - lists: The lists of words.
        public static func words(id: String, class: String, lists: [String]) -> Detector {
            Detector(id: id, class: `class`, kind: .words(lists: lists))
        }

        /// Finds names only an operator may use, such as "support", each as whole words.
        ///
        /// - Parameters:
        ///   - id: The detector's ID.
        ///   - class: The class of what it finds.
        ///   - lists: The lists of names.
        public static func reservedNames(id: String, class: String, lists: [String]) -> Detector {
            Detector(id: id, class: `class`, kind: .reservedNames(lists: lists))
        }
    }

    /// What a detector looks for, with the settings its document holds.
    enum DetectorKind: Sendable, Hashable {
        case digits(DigitsSettings)
        case checkedNumber(length: Int, checksum: Checksum, maxGap: Int)
        case links(LinksSettings)
        case email(spelledForms: [String])
        case words(lists: [String])
        case reservedNames(lists: [String])
    }

    /// A digits detector's settings.
    struct DigitsSettings: Sendable, Hashable {
        var minRun: Int
        var maxGap: Int
        var numberWords: [String]
        var multipliers: [String]
        var prefixes: [String]
        var leading: [Int]
    }

    /// A links detector's settings.
    struct LinksSettings: Sendable, Hashable {
        var schemes: [String]
        var tlds: [String]
        var spelledForms: [String]
        var hosts: [String]
        var allowedHosts: [String]
    }
}

// MARK: - Matching numbers

extension TextScreen {
    /// A detector made ready to match: its lists folded and indexed, so a text is read once, in time linear in its
    /// length.
    enum Matcher: Sendable {
        case digits(DigitsMatcher)
        case checkedNumber(CheckedNumberMatcher)
        case links(LinksMatcher)
        case email(EmailMatcher)
        case words(WordsMatcher)

        /// The stretches of `text` the detector finds.
        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            switch self {
            case .digits(let matcher): matcher.spans(in: text)
            case .checkedNumber(let matcher): matcher.spans(in: text)
            case .links(let matcher): matcher.spans(in: text)
            case .email(let matcher): matcher.spans(in: text)
            case .words(let matcher): matcher.spans(in: text)
            }
        }
    }

    /// A run of digits: its digits, and the folded characters from its first to its last.
    struct DigitRun {
        var digits: [Int]
        var range: Range<Int>
    }

    /// The characters between two digits, counted as the text shows them: the folded characters of one character of
    /// the text, such as the emoji of a family, count once.
    struct DigitGap {
        private(set) var count = 0
        private var lastPiece: Int?

        mutating func add(piece: Int) {
            if piece != lastPiece {
                count += 1
                lastPiece = piece
            }
        }
    }

    /// Reads runs of digits: digits and number words, each repeated by a multiplier before it, with at most `maxGap`
    /// characters of spaces, punctuation or symbols between two of them.
    struct DigitRunReader: Sendable {
        var maxGap: Int
        var numberWords: [String: Int] = [:]
        var multipliers: [String: Int] = [:]

        /// The runs of `text`, in order.
        func runs(in text: ScreenedText) -> [DigitRun] {
            var runs: [DigitRun] = []
            var current: DigitRun?
            var gap = DigitGap()
            func end() {
                if let run = current {
                    runs.append(run)
                }
                current = nil
            }
            func append(_ digits: [Int], _ range: Range<Int>) {
                if var run = current {
                    run.digits += digits
                    run.range = run.range.lowerBound..<range.upperBound
                    current = run
                } else {
                    current = DigitRun(digits: digits, range: range)
                }
                gap = DigitGap()
            }
            var index = 0
            while index < text.count {
                switch text.roles[index] {
                case .digit(let value):
                    append([value], index..<index + 1)
                    index += 1
                case .letter:
                    if let unit = wordUnit(at: index, in: text) {
                        append(unit.digits, unit.range)
                        index = unit.range.upperBound
                    } else {
                        end()
                        index += 1
                    }
                case .separator:
                    if current != nil {
                        gap.add(piece: text.pieces[index])
                        if gap.count > maxGap {
                            end()
                        }
                    }
                    index += 1
                }
            }
            end()
            return runs
        }

        /// The digits of the number word, or the multiplier and the digit after it, that starts at `index`; nil when
        /// no such word starts there.
        private func wordUnit(at index: Int, in text: ScreenedText) -> (digits: [Int], range: Range<Int>)? {
            guard let word = text.word(startingAt: index) else { return nil }
            if let value = numberWords[word.text] {
                return ([value], word.range)
            }
            guard let times = multipliers[word.text], let next = digit(after: word.range.upperBound, in: text) else {
                return nil
            }
            return (Array(repeating: next.value, count: times), word.range.lowerBound..<next.end)
        }

        /// The digit or number word after `position`, past at most `maxGap` characters between; nil when there's none.
        private func digit(after position: Int, in text: ScreenedText) -> (value: Int, end: Int)? {
            var gap = DigitGap()
            var index = position
            while index < text.count, text.roles[index] == .separator {
                gap.add(piece: text.pieces[index])
                guard gap.count <= maxGap else { return nil }
                index += 1
            }
            guard index < text.count else { return nil }
            if case .digit(let value) = text.roles[index] {
                return (value, index + 1)
            }
            if let word = text.word(startingAt: index), let value = numberWords[word.text] {
                return (value, word.range.upperBound)
            }
            return nil
        }
    }

    /// A digits detector made ready.
    struct DigitsMatcher: Sendable {
        var reader: DigitRunReader
        var minRun: Int
        var prefixes: [[Int]]
        var leading: Set<Int>
        var `class`: String

        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            reader.runs(in: text)
                .filter { isNumber($0.digits) }
                .map { ScreenedText.Span(range: $0.range, class: `class`) }
        }

        /// Whether `digits` make a number: as they are, or after one of the prefixes.
        private func isNumber(_ digits: [Int]) -> Bool {
            isNumber(withoutPrefix: digits[...])
                || prefixes.contains { digits.starts(with: $0) && isNumber(withoutPrefix: digits.dropFirst($0.count)) }
        }

        private func isNumber(withoutPrefix digits: ArraySlice<Int>) -> Bool {
            digits.count >= minRun && (leading.isEmpty || digits.first.map(leading.contains) == true)
        }
    }

    /// A checked-number detector made ready.
    struct CheckedNumberMatcher: Sendable {
        var reader: DigitRunReader
        var length: Int
        var checksum: Checksum
        var `class`: String

        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            reader.runs(in: text)
                .filter { $0.digits.count == length && checksum.validates($0.digits) }
                .map { ScreenedText.Span(range: $0.range, class: `class`) }
        }
    }
}
