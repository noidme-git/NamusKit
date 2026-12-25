import Foundation
import NamusKitCore

/// Decides whether to show a subject, from what the person blocks, what the operator denies and labels, and the
/// warnings set on it: one decision for every list an app filters, such as a feed, search results or a chat list.
///
/// ```swift
/// let policy = VisibilityPolicy(operators: [operatorKey], namespace: "example.moderation")
/// switch policy.visibility(of: subject, text: post.text, labels: labels, blocks: blocks.snapshot, deny: denyList) {
/// case .show: show(post)
/// case .warn(let warning): showBehind(warning, post)
/// case .hide: break
/// }
/// ```
///
/// It checks in this order, and the first that applies decides:
///
/// 1. a person, a subject or a place it sits in that the person blocked: ``ContentVisibility/HideReason/blocked``;
/// 2. the operator's deny list: ``ContentVisibility/HideReason/denied``;
/// 3. one of the operator's ``hidingLabels``: ``ContentVisibility/HideReason/labelled``;
/// 4. with an ``approvalLabel``, no such label from the operator:
///    ``ContentVisibility/HideReason/awaitingApproval``;
/// 5. a word or topic the person blocked in the text: ``ContentVisibility/HideReason/blockedWord``;
/// 6. one of the operator's ``warningLabels``, then the author's own warning, while the policy honours it:
///    ``ContentVisibility/warn(_:)``;
/// 7. otherwise, ``ContentVisibility/show``.
///
/// Only the labels the ``operators`` issued in their ``namespace`` count, on the subject itself or on where it sits,
/// such as the item a photo belongs to; anyone else's are ignored. An operator's labels carry no reasons, so its
/// warning has none.
///
/// Blocked words and topics are matched as whole words, in the text and the blocked word folded alike: case, accents
/// and width ignored, digits in any script read as 0 to 9, what keyboards type differently for one word taken as one,
/// and any run of spaces, tabs and line breaks read as one space. In scripts written without spaces between words, such
/// as Chinese, Japanese and Thai, they match anywhere.
/// Pure value code: it doesn't log.
public struct VisibilityPolicy: Sendable, Hashable {
    /// The operators whose labels count.
    public var operators: Set<PersonID>
    /// The namespace the operators' labels are in.
    public var namespace: String
    /// The labels that hide what they're on.
    public var hidingLabels: Set<String>
    /// The labels that put a warning before what they're on.
    public var warningLabels: Set<String>
    /// The label an operator approves with, when only what it approved shows; nil when everything may show unlabelled.
    public var approvalLabel: String?
    /// Whether a warning the author set puts a warning before what they made.
    public var honoursAuthorWarnings: Bool

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - operators: The operators whose labels count.
    ///   - namespace: The namespace their labels are in, as the operator's configuration names it.
    ///   - hidingLabels: The labels that hide; "removed" and "held" by default.
    ///   - warningLabels: The labels that warn; "warning" by default.
    ///   - approvalLabel: The label an operator approves with, when only what it approved shows; nil by default.
    ///   - honoursAuthorWarnings: Whether authors' own warnings warn; true by default.
    public init(
        operators: Set<PersonID>,
        namespace: String,
        hidingLabels: Set<String> = ["removed", "held"],
        warningLabels: Set<String> = ["warning"],
        approvalLabel: String? = nil,
        honoursAuthorWarnings: Bool = true
    ) {
        self.operators = operators
        self.namespace = namespace
        self.hidingLabels = hidingLabels
        self.warningLabels = warningLabels
        self.approvalLabel = approvalLabel
        self.honoursAuthorWarnings = honoursAuthorWarnings
    }

    /// Whether to show `subject`, and how.
    ///
    /// The operator's labels and deny list are always passed, as the person's blocks are, so no list an app filters
    /// leaves the operator out; an app with no operator passes none.
    ///
    /// - Parameters:
    ///   - subject: What may be shown.
    ///   - text: Its text, matched against the blocked words and topics; nil when it has none.
    ///   - authorWarning: The warning its author set; nil when they set none.
    ///   - labels: The labels on it, on where it sits, or on anything else: only the operators' on the subject or
    ///     where it sits count.
    ///   - blocks: What the person blocks.
    ///   - deny: What the operator denies, as its feed gives it.
    public func visibility(
        of subject: ReportSubject,
        text: String? = nil,
        authorWarning: ContentWarning? = nil,
        labels: [ContentLabel],
        blocks: BlockList.Snapshot,
        deny: DenyList
    ) -> ContentVisibility {
        if isBlocked(subject, in: blocks) {
            return .hide(.blocked)
        }
        if deny.denies(subject) {
            return .hide(.denied)
        }
        let values = operatorLabels(on: subject, in: labels)
        if !values.isDisjoint(with: hidingLabels) {
            return .hide(.labelled)
        }
        if let approvalLabel, !values.contains(approvalLabel) {
            return .hide(.awaitingApproval)
        }
        if let text, holdsBlockedWord(text, in: blocks) {
            return .hide(.blockedWord)
        }
        if !values.isDisjoint(with: warningLabels) {
            return .warn(ContentWarning(source: .operator))
        }
        if honoursAuthorWarnings, let authorWarning {
            return .warn(authorWarning)
        }
        return .show
    }

    // MARK: Internals

    /// Whether the person blocked who made `subject`, the subject itself, or where it sits.
    private func isBlocked(_ subject: ReportSubject, in blocks: BlockList.Snapshot) -> Bool {
        let items: [BlockList.Item?] = [
            subject.owner.map(BlockList.Item.person),
            .subject(subject.subjectID),
            subject.context.map(BlockList.Item.subject)
        ]
        return items.contains { $0.map(blocks.contains) == true }
    }

    /// The values of the operators' labels in the namespace, on `subject` or where it sits.
    private func operatorLabels(on subject: ReportSubject, in labels: [ContentLabel]) -> Set<String> {
        Set(labels.lazy
            .filter { operators.contains($0.issuer) && $0.namespace == namespace }
            .filter { $0.subjectID == subject.subjectID || $0.subjectID == subject.context }
            .map(\.value))
    }

    /// Whether `text` holds a word or topic the person blocked, as a whole word, both folded.
    private func holdsBlockedWord(_ text: String, in blocks: BlockList.Snapshot) -> Bool {
        let words = blocks.items.keys.compactMap { item -> String? in
            switch item {
            case .word(let word), .topic(let word): word
            case .person, .subject: nil
            }
        }
        guard !words.isEmpty else { return false }
        let folded = WholeWords.prepare(text)
        return words.contains { WholeWords.find(WholeWords.prepare($0), in: folded) }
    }
}

/// Finding a word in text as a whole word: not as part of a longer one, in scripts that put spaces between words.
private enum WholeWords {
    /// `text` as it's matched: folded, and each run of spaces, tabs and line breaks one space, so a phrase matches
    /// however it's spaced or broken across lines.
    static func prepare(_ text: String) -> String {
        var spaced = String.UnicodeScalarView()
        var isInSpace = false
        for scalar in TextFolding.fold(text, locale: nil).unicodeScalars {
            if scalar.properties.isWhitespace {
                if !isInSpace {
                    spaced.append(" ")
                }
                isInSpace = true
            } else {
                spaced.append(scalar)
                isInSpace = false
            }
        }
        return String(spaced)
    }

    /// Whether `word` is in `text` as a whole word: at each end a word's letter, mark or digit meets something that
    /// isn't one, or the text's end, unless either side is in a script written without spaces. Blank words are in no
    /// text.
    static func find(_ word: String, in text: String) -> Bool {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
        guard let first = word.first, let last = word.last else { return false }
        let scalars = text.unicodeScalars
        var start = scalars.startIndex
        while let range = scalars[start...].firstRange(of: word) {
            let before = range.lowerBound > scalars.startIndex ? scalars[scalars.index(before: range.lowerBound)] : nil
            let after = range.upperBound < scalars.endIndex ? scalars[range.upperBound] : nil
            if isEdge(between: before, and: first), isEdge(between: last, and: after) {
                return true
            }
            start = scalars.index(after: range.lowerBound)
        }
        return false
    }

    /// Whether a word may end between `left` and `right`, nil standing for the text's end.
    private static func isEdge(between left: Unicode.Scalar?, and right: Unicode.Scalar?) -> Bool {
        guard let left, let right, isWordPart(left), isWordPart(right) else { return true }
        return isUnspaced(left) || isUnspaced(right)
    }

    /// Whether `scalar` is part of a word: a letter, a mark or a digit.
    private static func isWordPart(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return properties.isAlphabetic
        }
    }

    /// Whether `scalar` is in a script written without spaces between words: Han, kana, Thai, Lao, Myanmar or Khmer.
    private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isIdeographic || unspacedBlocks.contains { $0.contains(scalar.value) }
    }

    /// Thai, Lao, Myanmar, Khmer, Hiragana, Katakana and its phonetic extensions.
    private static let unspacedBlocks: [ClosedRange<UInt32>] = [
        0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x31F0...0x31FF
    ]
}
