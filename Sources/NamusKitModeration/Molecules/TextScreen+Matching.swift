import Foundation

// MARK: - Matching words, links and email addresses

extension TextScreen {
    /// A phrase's words after its first, and its class.
    struct Phrase: Sendable {
        var rest: [String]
        var `class`: String
    }

    /// Listed words, folded and indexed by how they match.
    struct WordsMatcher: Sendable {
        private var tokens: [String: [String]] = [:]
        private var prefixes: [String: [String]] = [:]
        private var prefixLengths: Set<Int> = []
        private var skeletons: [String: [String]] = [:]
        private var phrases: [String: [Phrase]] = [:]

        /// Adds an entry of `words`, folded, found as `class`.
        mutating func add(_ words: [String], class: String, mode: WordMode) {
            switch mode {
            case .token:
                tokens[words[0], default: []].append(`class`)
            case .prefix:
                prefixes[words[0], default: []].append(`class`)
                prefixLengths.insert(words[0].count)
            case .skeleton:
                skeletons[Self.skeleton(of: words[0]), default: []].append(`class`)
            case .phrase:
                phrases[words[0], default: []].append(Phrase(rest: Array(words.dropFirst()), class: `class`))
            }
        }

        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            var spans: [ScreenedText.Span] = []
            for (index, word) in text.words.enumerated() {
                var classes = tokens[word.text] ?? []
                if !prefixLengths.isEmpty {
                    let length = word.text.count
                    for prefixLength in prefixLengths where prefixLength <= length {
                        classes += prefixes[String(word.text.prefix(prefixLength))] ?? []
                    }
                }
                if !skeletons.isEmpty {
                    classes += skeletons[Self.skeleton(of: word.text)] ?? []
                }
                spans += classes.map { ScreenedText.Span(range: word.range, class: $0) }
                for (phrase, end) in matchingPhrases(at: index, in: text) {
                    spans.append(ScreenedText.Span(range: word.range.lowerBound..<end, class: phrase.class))
                }
            }
            return spans
        }

        /// The phrases matching the words from `index` on, each with the end of its last word.
        func matchingPhrases(at index: Int, in text: ScreenedText) -> [(phrase: Phrase, end: Int)] {
            guard let candidates = phrases[text.words[index].text] else { return [] }
            return candidates.compactMap { phrase in
                let last = index + phrase.rest.count
                guard last < text.words.count else { return nil }
                for (offset, word) in phrase.rest.enumerated() where text.words[index + 1 + offset].text != word {
                    return nil
                }
                return (phrase, text.words[last].range.upperBound)
            }
        }

        /// `word` with each run of one character written once.
        static func skeleton(of word: String) -> String {
            var skeleton = ""
            for character in word where character != skeleton.last {
                skeleton.append(character)
            }
            return skeleton
        }
    }

    /// Hosts or endings, folded, matched against the last labels of a host.
    struct HostSet: Sendable {
        private var entries: Set<String> = []
        private var maximumLabels = 0

        var isEmpty: Bool { entries.isEmpty }

        mutating func insert(_ labels: [String]) {
            entries.insert(labels.joined(separator: "."))
            maximumLabels = max(maximumLabels, labels.count)
        }

        /// Whether the host's last labels are an entry; when `leavingAName` is true, at least one label must come
        /// before them, as a domain's name comes before its ending.
        func matches(_ labels: [String], leavingAName: Bool = false) -> Bool {
            let limit = min(maximumLabels, labels.count - (leavingAName ? 1 : 0))
            guard limit >= 1 else { return false }
            return (1...limit).contains { entries.contains(labels.suffix($0).joined(separator: ".")) }
        }
    }

    /// A links detector made ready.
    struct LinksMatcher: Sendable {
        var schemes: Set<String>
        var tlds: HostSet
        var hosts: HostSet
        var allowedHosts: HostSet
        var spelledForms: WordsMatcher
        var `class`: String

        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            let withSchemes = linksWithSchemes(in: text)
            var spans = withSchemes.filter { $0.isFound }.map { $0.range }
            spans += bareDomains(in: text, outside: withSchemes.map { $0.range })
            for index in text.words.indices.dropFirst() {
                for (_, end) in spelledForms.matchingPhrases(at: index, in: text) {
                    spans.append(text.words[index - 1].range.lowerBound..<end)
                }
            }
            return spans.map { ScreenedText.Span(range: $0, class: `class`) }
        }

        /// The links with a listed scheme, each from its scheme to the end of its host, and whether it's found: it
        /// isn't when its host is allowed.
        private func linksWithSchemes(in text: ScreenedText) -> [(range: Range<Int>, isFound: Bool)] {
            guard !schemes.isEmpty else { return [] }
            var links: [(range: Range<Int>, isFound: Bool)] = []
            for index in 0..<max(text.count - 2, 0) where text.characters[index] == ":"
                && text.characters[index + 1] == "/" && text.characters[index + 2] == "/" {
                var start = index
                while start > 0, text.roles[start - 1] != .separator {
                    start -= 1
                }
                guard start < index, schemes.contains(String(text.characters[start..<index])) else { continue }
                let host = text.hostLabels(at: index + 3)
                guard let last = host.last else { continue }
                let labels = host.map { String(text.characters[$0]) }
                links.append((start..<last.upperBound, !allowedHosts.matches(labels)))
            }
            return links
        }

        /// The bare domains ending on the TLD lists, and the listed hosts, outside `links`.
        private func bareDomains(in text: ScreenedText, outside links: [Range<Int>]) -> [Range<Int>] {
            guard !tlds.isEmpty || !hosts.isEmpty else { return [] }
            var domains: [Range<Int>] = []
            var nextLink = 0
            var index = 0
            while index < text.count {
                guard text.isLabel(index), index == 0 || !text.isLabel(index - 1) else {
                    index += 1
                    continue
                }
                let host = text.hostLabels(at: index)
                index = host.last?.upperBound ?? index + 1
                guard host.count >= 2, let first = host.first, let last = host.last else { continue }
                let range = first.lowerBound..<last.upperBound
                while nextLink < links.count, links[nextLink].upperBound <= range.lowerBound {
                    nextLink += 1
                }
                if nextLink < links.count, links[nextLink].lowerBound <= range.lowerBound,
                   range.upperBound <= links[nextLink].upperBound {
                    continue
                }
                let labels = host.map { String(text.characters[$0]) }
                if !allowedHosts.matches(labels), hosts.matches(labels) || tlds.matches(labels, leavingAName: true) {
                    domains.append(range)
                }
            }
            return domains
        }
    }

    /// An email detector made ready.
    struct EmailMatcher: Sendable {
        var spelledForms: WordsMatcher
        var `class`: String

        func spans(in text: ScreenedText) -> [ScreenedText.Span] {
            (addresses(in: text) + spelledOutAddresses(in: text)).map { ScreenedText.Span(range: $0, class: `class`) }
        }

        /// The addresses with an at sign, spaces allowed on either side of it.
        private func addresses(in text: ScreenedText) -> [Range<Int>] {
            var spans: [Range<Int>] = []
            for index in 0..<text.count where text.characters[index] == "@" {
                var end = index
                while end > 0, text.characters[end - 1].isWhitespace {
                    end -= 1
                }
                var domain = index + 1
                while domain < text.count, text.characters[domain].isWhitespace {
                    domain += 1
                }
                if let start = nameStart(endingAt: end, in: text),
                   let addressEnd = domainEnd(startingAt: domain, in: text) {
                    spans.append(start..<addressEnd)
                }
            }
            return spans
        }

        /// The addresses whose at sign is spelled out from the lists.
        private func spelledOutAddresses(in text: ScreenedText) -> [Range<Int>] {
            var spans: [Range<Int>] = []
            for index in text.words.indices {
                let forms = spelledForms.matchingPhrases(at: index, in: text)
                guard !forms.isEmpty else { continue }
                // A spelled-out at sign stands apart: at least one character between it and the name, and between it
                // and the domain. An "at" inside a name, as in "stay-at-home", isn't one, and each name and each gap
                // is read only from the at sign beside it, so the work stays linear.
                let atSign = text.words[index].range.lowerBound
                var nameEnd = atSign
                while nameEnd > 0, isBetween(nameEnd - 1, in: text) {
                    nameEnd -= 1
                }
                guard nameEnd < atSign, let start = nameStart(endingAt: nameEnd, in: text) else { continue }
                for (_, end) in forms {
                    var domain = end
                    while domain < text.count, isBetween(domain, in: text) {
                        domain += 1
                    }
                    if domain > end, let addressEnd = domainEnd(startingAt: domain, in: text) {
                        spans.append(start..<addressEnd)
                    }
                }
            }
            return spans
        }

        /// Where the name that ends at `nameEnd` starts, past any dots it starts with; nil when there's no name.
        private func nameStart(endingAt nameEnd: Int, in text: ScreenedText) -> Int? {
            var start = nameEnd
            while start > 0, isInName(start - 1, in: text) {
                start -= 1
            }
            while start < nameEnd, text.characters[start] == "." {
                start += 1
            }
            return start < nameEnd ? start : nil
        }

        /// Where the domain that starts at `domainStart` ends; nil when it has one label, or its last label isn't two
        /// letters or more.
        private func domainEnd(startingAt domainStart: Int, in text: ScreenedText) -> Int? {
            let host = text.hostLabels(at: domainStart)
            guard host.count >= 2, let last = host.last, last.count >= 2,
                  last.allSatisfy({ text.roles[$0] == .letter }) else { return nil }
            return last.upperBound
        }

        /// Whether the character at `index` may be in an address's name: a letter, a digit, or `.`, `_`, `%`, `+`
        /// or `-`.
        private func isInName(_ index: Int, in text: ScreenedText) -> Bool {
            text.roles[index] != .separator || "._%+-".contains(text.characters[index])
        }

        /// Whether the character at `index` may sit between a name and a spelled-out at sign, or the at sign and the
        /// domain: a space, or punctuation or a symbol that can't be in an address.
        private func isBetween(_ index: Int, in text: ScreenedText) -> Bool {
            text.roles[index] == .separator && !"._%+-@".contains(text.characters[index])
        }
    }
}
