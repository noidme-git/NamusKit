import Foundation

// MARK: - Checking and making ready

extension TextScreen.Matcher {
    /// The matchers for `detectors` over `lists`, once every value, and `limits`, is checked as the format allows.
    static func make(
        detectors: [TextScreen.Detector],
        lists: [String: [TextScreen.Entry]],
        limits: TextScreen.Limits
    ) throws(TextScreen.DocumentError) -> [TextScreen.Matcher] {
        let limitsPath = TextScreen.DocumentPath.root.appending("limits")
        guard TextScreen.FormatRules.maxLength.contains(limits.maximumLength) else {
            throw limitsPath.appending("maxLength").error(.outOfRange)
        }
        guard TextScreen.FormatRules.maxFindings.contains(limits.maximumFindings) else {
            throw limitsPath.appending("maxFindings").error(.outOfRange)
        }
        let listsPath = TextScreen.DocumentPath.root.appending("lists")
        var folded: [String: [TextScreen.FoldedEntry]] = [:]
        for (name, entries) in lists.sorted(by: { $0.key < $1.key }) {
            let path = listsPath.appending(name)
            guard TextScreen.FormatRules.isName(name) else { throw path.error(.invalidName) }
            var foldedEntries: [TextScreen.FoldedEntry] = []
            for (index, entry) in entries.enumerated() {
                foldedEntries.append(try TextScreen.FoldedEntry(entry, at: path.appending(index)))
            }
            folded[name] = foldedEntries
        }
        var checker = TextScreen.DetectorChecker(lists: folded)
        var matchers: [TextScreen.Matcher] = []
        let detectorsPath = TextScreen.DocumentPath.root.appending("detectors")
        for (index, detector) in detectors.enumerated() {
            matchers.append(try checker.matcher(for: detector, at: detectorsPath.appending(index)))
        }
        return matchers
    }
}

extension TextScreen {
    /// What the format allows of names, numbers and strings.
    enum FormatRules {
        static let minRun = 1...64
        static let maxGap = 0...16
        static let length = 2...64
        static let digit = 0...9
        static let multiplier = 2...9
        static let prefixLength = 1...8
        static let schemeLength = 1...32
        static let nameLength = 1...64
        static let maxLength = 1...1_000_000
        static let maxFindings = 1...10_000

        /// Whether `name` is lowercase ASCII letters and digits in words joined by `.` or `-`, at most 64 bytes.
        static func isName(_ name: String) -> Bool {
            let bytes = Array(name.utf8)
            guard nameLength.contains(bytes.count) else { return false }
            var afterJoiner = true
            for byte in bytes {
                if isDigit(byte) || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) {
                    afterJoiner = false
                } else if byte == UInt8(ascii: ".") || byte == UInt8(ascii: "-"), !afterJoiner {
                    afterJoiner = true
                } else {
                    return false
                }
            }
            return !afterJoiner
        }

        /// Whether `scheme` is an ASCII letter, then ASCII letters and digits, at most 32 of them.
        static func isScheme(_ scheme: String) -> Bool {
            let bytes = Array(scheme.utf8)
            guard schemeLength.contains(bytes.count), let first = bytes.first, isLetter(first) else { return false }
            return bytes.allSatisfy { isLetter($0) || isDigit($0) }
        }

        /// The digits of `prefix` when it's 1 to 8 ASCII digits; nil otherwise.
        static func prefixDigits(of prefix: String) -> [Int]? {
            let bytes = Array(prefix.utf8)
            guard prefixLength.contains(bytes.count), bytes.allSatisfy(isDigit) else { return nil }
            return bytes.map { Int($0 - UInt8(ascii: "0")) }
        }

        /// `host`'s labels, folded, when it's labels of letters, digits and hyphens joined by single dots; nil
        /// otherwise.
        static func hostLabels(of host: String) -> [String]? {
            let text = ScreenedText(host[...])
            let labels = text.hostLabels(at: 0)
            guard let last = labels.last, last.upperBound == text.count else { return nil }
            return labels.map { String(text.characters[$0]) }
        }

        private static func isLetter(_ byte: UInt8) -> Bool {
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
        }

        private static func isDigit(_ byte: UInt8) -> Bool {
            (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
        }
    }

    /// A list's entry with its own parts checked, and its words folded.
    struct FoldedEntry {
        let entry: Entry
        let words: [String]
        let path: DocumentPath

        init(_ entry: Entry, at path: DocumentPath) throws(DocumentError) {
            self.entry = entry
            self.path = path
            words = ScreenedText.words(of: entry.text)
            guard !words.isEmpty else { throw textPath.error(.invalidValue) }
            if let `class` = entry.class, !FormatRules.isName(`class`) {
                throw path.appending("class").error(.invalidName)
            }
        }

        /// Where the entry's text is: the entry itself when it's written as its text alone.
        var textPath: DocumentPath {
            entry.value == nil && entry.class == nil && entry.mode == nil ? path : path.appending("text")
        }

        /// Checks the entry's value, which must be in `value` when it's given and absent otherwise, and refuses a
        /// class or a mode unless `withWordParts`.
        func check(value: ClosedRange<Int>? = nil, withWordParts: Bool = false) throws(DocumentError) {
            if let value {
                guard let number = entry.value else { throw path.appending("value").error(.missingKey) }
                guard value.contains(number) else { throw path.appending("value").error(.outOfRange) }
            } else if entry.value != nil {
                throw path.appending("value").error(.unexpectedKey)
            }
            guard !withWordParts else { return }
            if entry.class != nil {
                throw path.appending("class").error(.unexpectedKey)
            }
            if entry.mode != nil {
                throw path.appending("mode").error(.unexpectedKey)
            }
        }

        /// The entry's one word, refusing an entry of several.
        func oneWord() throws(DocumentError) -> String {
            guard words.count == 1 else { throw textPath.error(.invalidValue) }
            return words[0]
        }
    }

    /// Checks each detector's values, and the entries of the lists it reads, at their paths, and makes it ready.
    struct DetectorChecker {
        let lists: [String: [FoldedEntry]]
        private var ids: Set<String> = []

        init(lists: [String: [FoldedEntry]]) {
            self.lists = lists
        }

        mutating func matcher(for detector: Detector, at path: DocumentPath) throws(DocumentError) -> Matcher {
            guard FormatRules.isName(detector.id) else { throw path.appending("id").error(.invalidName) }
            guard ids.insert(detector.id).inserted else { throw path.appending("id").error(.repeatedID) }
            guard FormatRules.isName(detector.class) else { throw path.appending("class").error(.invalidName) }
            switch detector.kind {
            case .digits(let digits):
                return .digits(try digitsMatcher(digits, class: detector.class, at: path))
            case let .checkedNumber(length, checksum, maxGap):
                try check(length, in: FormatRules.length, at: path.appending("length"))
                try check(maxGap, in: FormatRules.maxGap, at: path.appending("maxGap"))
                return .checkedNumber(CheckedNumberMatcher(
                    reader: DigitRunReader(maxGap: maxGap), length: length, checksum: checksum, class: detector.class
                ))
            case .links(let links):
                return .links(try linksMatcher(links, class: detector.class, at: path))
            case .email(let spelledForms):
                return .email(EmailMatcher(
                    spelledForms: try phrases(spelledForms, class: detector.class, at: path.appending("spelledForms")),
                    class: detector.class
                ))
            case .words(let names):
                var matcher = WordsMatcher()
                for entry in try entries(of: names, at: path.appending("lists")) {
                    try entry.check(withWordParts: true)
                    let mode = entry.entry.mode ?? .token
                    let words = mode == .phrase ? entry.words : [try entry.oneWord()]
                    matcher.add(words, class: entry.entry.class ?? detector.class, mode: mode)
                }
                return .words(matcher)
            case .reservedNames(let names):
                return .words(try phrases(names, class: detector.class, at: path.appending("lists")))
            }
        }

        private func digitsMatcher(_ digits: DigitsSettings, class: String, at path: DocumentPath)
            throws(DocumentError) -> DigitsMatcher {
            try check(digits.minRun, in: FormatRules.minRun, at: path.appending("minRun"))
            try check(digits.maxGap, in: FormatRules.maxGap, at: path.appending("maxGap"))
            var reader = DigitRunReader(maxGap: digits.maxGap)
            reader.numberWords = try values(
                of: digits.numberWords, in: FormatRules.digit, at: path.appending("numberWords")
            )
            reader.multipliers = try values(
                of: digits.multipliers, in: FormatRules.multiplier, at: path.appending("multipliers")
            )
            var prefixes: [[Int]] = []
            for (index, prefix) in digits.prefixes.enumerated() {
                guard let prefixDigits = FormatRules.prefixDigits(of: prefix) else {
                    throw path.appending("prefixes").appending(index).error(.invalidValue)
                }
                prefixes.append(prefixDigits)
            }
            for (index, digit) in digits.leading.enumerated() {
                try check(digit, in: FormatRules.digit, at: path.appending("leading").appending(index))
            }
            return DigitsMatcher(
                reader: reader, minRun: digits.minRun, prefixes: prefixes, leading: Set(digits.leading), class: `class`
            )
        }

        private func linksMatcher(_ links: LinksSettings, class: String, at path: DocumentPath)
            throws(DocumentError) -> LinksMatcher {
            var schemes: Set<String> = []
            for (index, scheme) in links.schemes.enumerated() {
                guard FormatRules.isScheme(scheme) else {
                    throw path.appending("schemes").appending(index).error(.invalidValue)
                }
                schemes.insert(scheme.lowercased())
            }
            let tlds = try hostSet(of: links.tlds, at: path.appending("tlds"))
            let spelledForms = try phrases(links.spelledForms, class: `class`, at: path.appending("spelledForms"))
            let hosts = try hostSet(of: links.hosts, at: path.appending("hosts"))
            var allowedHosts = HostSet()
            for (index, host) in links.allowedHosts.enumerated() {
                guard let labels = FormatRules.hostLabels(of: host) else {
                    throw path.appending("allowedHosts").appending(index).error(.invalidValue)
                }
                allowedHosts.insert(labels)
            }
            return LinksMatcher(
                schemes: schemes, tlds: tlds, hosts: hosts, allowedHosts: allowedHosts, spelledForms: spelledForms,
                class: `class`
            )
        }

        /// The number words or multipliers of the lists `names`, each one word with a value in `range`; a word
        /// listed again keeps its first value.
        private func values(of names: [String], in range: ClosedRange<Int>, at path: DocumentPath)
            throws(DocumentError) -> [String: Int] {
            var values: [String: Int] = [:]
            for entry in try entries(of: names, at: path) {
                try entry.check(value: range)
                let word = try entry.oneWord()
                if values[word] == nil {
                    values[word] = entry.entry.value
                }
            }
            return values
        }

        /// The hosts of the lists `names`, each entry checked as a host.
        private func hostSet(of names: [String], at path: DocumentPath) throws(DocumentError) -> HostSet {
            var hosts = HostSet()
            for entry in try entries(of: names, at: path) {
                try entry.check()
                guard let labels = FormatRules.hostLabels(of: entry.entry.text) else {
                    throw entry.textPath.error(.invalidValue)
                }
                hosts.insert(labels)
            }
            return hosts
        }

        /// The entries of the lists `names` as phrases of `class`, each entry its text alone.
        private func phrases(_ names: [String], class: String, at path: DocumentPath) throws(DocumentError)
            -> WordsMatcher {
            var matcher = WordsMatcher()
            for entry in try entries(of: names, at: path) {
                try entry.check()
                matcher.add(entry.words, class: `class`, mode: .phrase)
            }
            return matcher
        }

        /// The entries of the lists `names`, refusing a name no list has.
        private func entries(of names: [String], at path: DocumentPath) throws(DocumentError) -> [FoldedEntry] {
            var entries: [FoldedEntry] = []
            for (index, name) in names.enumerated() {
                guard let list = lists[name] else { throw path.appending(index).error(.unknownList) }
                entries += list
            }
            return entries
        }

        private func check(_ number: Int, in range: ClosedRange<Int>, at path: DocumentPath) throws(DocumentError) {
            guard range.contains(number) else { throw path.error(.outOfRange) }
        }
    }
}
