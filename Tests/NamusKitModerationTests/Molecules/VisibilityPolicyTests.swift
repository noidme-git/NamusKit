import Foundation
import NamusKitCore
import NamusKitModeration
import Testing

/// What to show: the policy's checks in their order, the labels that count, approval mode, and blocked words matched
/// as the person would read them.
struct VisibilityPolicyTests {
    let operatorID: PersonID
    let author: PersonID
    let item: ContentID
    let photo: ReportSubject
    let policy: VisibilityPolicy

    static let namespace = "example.moderation"
    static let date = Date(timeIntervalSince1970: 1_767_225_600)

    init() throws {
        operatorID = try #require(PersonID(rawValue: "operator"))
        author = try #require(PersonID(rawValue: "author"))
        item = try #require(ContentID(rawValue: "item-1"))
        photo = .media(try #require(ContentID(rawValue: "photo-1")), in: item, owner: author)
        policy = VisibilityPolicy(operators: [operatorID], namespace: Self.namespace)
    }

    func label(_ value: String, on subject: ContentID? = nil, by issuer: PersonID? = nil,
               namespace: String = VisibilityPolicyTests.namespace) -> ContentLabel {
        ContentLabel(
            subjectID: subject ?? photo.subjectID,
            namespace: namespace,
            value: value,
            issuer: issuer ?? operatorID,
            issuedDate: Self.date
        )
    }

    func blocks(_ items: BlockList.Item...) -> BlockList.Snapshot {
        BlockList.Snapshot(
            items: Dictionary(uniqueKeysWithValues: items.map { ($0, Self.date) }),
            updatedDate: Self.date
        )
    }

    func visibility(
        _ policy: VisibilityPolicy? = nil,
        text: String? = nil,
        authorWarning: ContentWarning? = nil,
        labels: [ContentLabel] = [],
        blocks: BlockList.Snapshot = .init(updatedDate: VisibilityPolicyTests.date),
        deny: DenyList = DenyList()
    ) -> ContentVisibility {
        (policy ?? self.policy).visibility(
            of: photo, text: text, authorWarning: authorWarning, labels: labels, blocks: blocks, deny: deny
        )
    }

    // MARK: The order

    @Test("The defaults: removed and held hide, warning warns, nothing waits for approval, authors' warnings count")
    func defaults() {
        #expect(policy.hidingLabels == ["removed", "held"])
        #expect(policy.warningLabels == ["warning"])
        #expect(policy.approvalLabel == nil)
        #expect(policy.honoursAuthorWarnings)
    }

    @Test("What nothing hides or warns about shows")
    func shows() {
        #expect(visibility(text: "A bicycle, barely used") == .show)
    }

    @Test("First, a blocked owner hides it, whatever comes after")
    func blockedOwnerFirst() {
        let everything = visibility(
            VisibilityPolicy(operators: [operatorID], namespace: Self.namespace, approvalLabel: "approved"),
            text: "spoiler",
            authorWarning: ContentWarning(source: .author),
            labels: [label("removed"), label("warning")],
            blocks: blocks(.person(author), .word("spoiler")),
            deny: DenyList(people: [author])
        )
        #expect(everything == .hide(.blocked))
    }

    @Test("A blocked subject, or a blocked place it sits in, hides it as blocked")
    func blockedSubject() {
        #expect(visibility(blocks: blocks(.subject(photo.subjectID))) == .hide(.blocked))
        #expect(visibility(blocks: blocks(.subject(item))) == .hide(.blocked))
    }

    @Test("Second, the deny list, over the labels, approval, words and warnings")
    func denyListSecond() {
        let result = visibility(
            VisibilityPolicy(operators: [operatorID], namespace: Self.namespace, approvalLabel: "approved"),
            text: "spoiler",
            labels: [label("removed"), label("warning")],
            blocks: blocks(.word("spoiler")),
            deny: DenyList(subjects: [item])
        )
        #expect(result == .hide(.denied))
    }

    @Test("Third, the operator's hiding labels, on the subject or where it sits, over approval and words")
    func hidingLabelsThird() {
        let approvalMode = VisibilityPolicy(
            operators: [operatorID], namespace: Self.namespace, approvalLabel: "approved"
        )
        #expect(visibility(approvalMode, text: "spoiler", labels: [label("removed")], blocks: blocks(.word("spoiler")))
            == .hide(.labelled))
        #expect(visibility(labels: [label("held", on: item)]) == .hide(.labelled))
        #expect(visibility(labels: [label("removed"), label("approved")]) == .hide(.labelled))
    }

    @Test("Fourth, in approval mode, what the operator hasn't approved waits, over words and warnings")
    func approvalFourth() {
        let approvalMode = VisibilityPolicy(
            operators: [operatorID], namespace: Self.namespace, approvalLabel: "approved"
        )
        #expect(visibility(approvalMode, text: "spoiler", labels: [label("warning")], blocks: blocks(.word("spoiler")))
            == .hide(.awaitingApproval))
        #expect(visibility(approvalMode, labels: [label("approved")]) == .show)
        #expect(visibility(approvalMode, labels: [label("approved", on: item)]) == .show)
        #expect(visibility(approvalMode, labels: [label("approved", by: author)]) == .hide(.awaitingApproval))
    }

    @Test("Fifth, a blocked word or topic in the text, over the warnings")
    func blockedWordsFifth() {
        let warned = visibility(
            text: "Big spoiler inside",
            authorWarning: ContentWarning(source: .author),
            labels: [label("warning")],
            blocks: blocks(.word("spoiler"))
        )
        #expect(warned == .hide(.blockedWord))
        #expect(visibility(text: "Tonight: #cricket", blocks: blocks(.topic("#cricket"))) == .hide(.blockedWord))
        #expect(visibility(text: nil, blocks: blocks(.word("spoiler"))) == .show)
    }

    @Test("Sixth, the operator's warning, then the author's, and the author's only while the policy honours them")
    func warningsSixth() {
        let authors = ContentWarning(reason: "Flashing lights", source: .author)
        #expect(visibility(authorWarning: authors, labels: [label("warning")])
            == .warn(ContentWarning(source: .operator)))
        #expect(visibility(authorWarning: authors) == .warn(authors))
        #expect(visibility(VisibilityPolicy(operators: [operatorID], namespace: Self.namespace,
                                            honoursAuthorWarnings: false), authorWarning: authors) == .show)
    }

    @Test("Labels from keys that aren't the operator's, or in another namespace, are ignored")
    func otherLabelsIgnored() {
        let stranger = label("removed", by: author)
        let elsewhere = label("removed", namespace: "other.namespace")
        let otherSubject = label("removed", on: ContentID(rawValue: "item-2"))
        #expect(visibility(labels: [stranger, elsewhere, otherSubject, label("warning", by: author)]) == .show)
    }

    // MARK: Words

    @Test(
        "A blocked word matches the text however it's written: across case, width, accents and script folding",
        arguments: [
            ("Spoiler", "SPOILER ahead"),
            ("spoiler", "ｓｐｏｉｌｅｒ!"),
            ("cafe", "Meet at the Café"),
            ("हिन्दी", "हिंदी फ़िल्म"),
            ("ज़िंदगी", "मेरी जिंदगी"),
            ("2024", "the २०२४ final"),
            ("猫", "我喜欢猫")
        ]
    )
    func wordsMatchFolded(word: String, text: String) {
        #expect(visibility(text: text, blocks: blocks(.word(word))) == .hide(.blockedWord))
    }

    @Test(
        "A blocked phrase matches across any run of spaces and line breaks, in the text or the phrase",
        arguments: [
            ("big deal", "a BIG\ndeal"),
            ("big deal", "It's a big  deal?"),
            ("big deal", "a big\u{3000}\tdeal"),
            ("big \n deal", "a big deal")
        ]
    )
    func phrasesMatchAcrossSpaces(word: String, text: String) {
        #expect(visibility(text: text, blocks: blocks(.word(word))) == .hide(.blockedWord))
    }

    @Test(
        "A blocked word matches only whole words, and a blank one matches nothing",
        arguments: [("ass", "a class act"), ("cat", "concatenate"), ("हिं", "हिंदी"), (" ", "a b"), ("", "text")]
    )
    func wordsMatchWhole(word: String, text: String) {
        #expect(visibility(text: text, blocks: blocks(.word(word))) == .show)
    }
}
