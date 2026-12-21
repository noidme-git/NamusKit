import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct VerificationListTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = VerificationListLook

    /// A check of the app's own, whose identifier the log must never write.
    static let background = VerificationKind.custom(
        id: "background-check",
        title: Text(verbatim: "Background checked"),
        systemImage: "shield"
    )

    /// One check in each status: a photo verified, an ID in review, a phone number not started, an email that failed.
    static let items: [VerificationList.Item] = [
        .init(Text(verbatim: "Photo"), kind: .photo, status: .verified),
        .init(
            Text(verbatim: "Government ID"),
            kind: .identity,
            status: .pending,
            detail: Text(verbatim: "Usually a day")
        ),
        .init(Text(verbatim: "Phone number"), kind: .phone, status: .notStarted),
        .init(Text(verbatim: "Email"), kind: .email, status: .failed, detail: Text(verbatim: "The link expired"))
    ]

    static func list(onVerify: @escaping (VerificationKind) -> Void = { _ in }) -> some View {
        VerificationList(items, onVerify: onVerify)
            .frame(width: 360)
    }

    @Test("A tap on Verify or Try Again runs the app's action with the kind, written at info, an app's kind redacted")
    func verify() {
        let log = ComponentLog()
        let events = VerificationListEvents(log: log.log)
        var started: [VerificationKind] = []
        Look.verify(.phone, events: events) { started.append($0) }
        Look.verify(Self.background, events: events) { started.append($0) }
        #expect(started == [.phone, Self.background])
        #expect(log.written == [
            Written(.info, "verifyTapped kind=phone"),
            Written(.info, "verifyTapped kind=custom id=<redacted>")
        ])
        #expect(!log.written.contains { $0.message.contains("background-check") })
    }

    @Test("It says where each check stands in the kit's words, with a shape and a tone, and offers what's left to do")
    func statuses() {
        let statuses = VerificationList.Status.allCases
        #expect(statuses == [.verified, .pending, .notStarted, .failed])
        #expect(statuses.map { String(localized: Look.statusWords($0)) } == [
            "Verified", "In review", "Not verified", "Couldn't verify"
        ])
        #expect(Set(statuses.map(Look.statusSymbol)).count == statuses.count, "each status has a shape of its own")
        #expect(statuses.map(Look.statusTone) == [.success, nil, nil, .danger])
        #expect(statuses.map { Look.actionWords($0).map { String(localized: $0) } } == [
            nil, nil, "Verify", "Try Again"
        ])
        #expect(statuses.map(Look.symbolColoring) == [.accent, .neutral, .neutral, .neutral])
    }

    @Test("A check is known by its kind, so a row keeps its place when its status changes")
    func identity() {
        let phone = VerificationList.Item(Text(verbatim: "Phone number"), kind: .phone, status: .notStarted)
        var checked = phone
        checked.status = .verified
        #expect(phone.id == "phone")
        #expect(checked.id == phone.id)
        #expect(checked != phone)
        #expect(VerificationList.Item(Text(verbatim: "Record"), kind: Self.background, status: .pending).id
            == "background-check")
    }

    @Test("It writes at debug how many checks are verified out of how many, as it appears and as that changes")
    func shown() {
        #expect(Look.counts(Self.items) == Look.Counts(verified: 1, total: 4))
        #expect(Look.counts([]) == Look.Counts(verified: 0, total: 0))
        let log = ComponentLog()
        var items = Self.items
        let stage = Stage(VerificationList(items) { _ in }.log(log.log))
        items[2].status = .verified
        stage.show(VerificationList(items) { _ in }.log(log.log))
        stage.show(VerificationList(items) { _ in }.log(log.log))
        #expect(log.written == [
            Written(.debug, "shown verified=1 total=4"),
            Written(.debug, "shown verified=2 total=4")
        ])
        #expect(!log.written.contains { $0.message.contains("Phone") || $0.message.contains("expired") })
    }

    @Test("VoiceOver hears where each check stands; a row that acts answers Voice Control to its name and its action")
    func accessibility() {
        #expect(AccessibilityWords(Look.statusAccessibility(.failed)).label == "Couldn't verify")
        #expect(Look.statusAccessibility(.verified).element == .ignoringParts, "the symbol says what the words do")
        let verify = Look.actionAccessibility(title: Text(verbatim: "Phone number"), action: Look.verifyWords)
        #expect(AccessibilityWords(verify).inputLabels == ["Phone number", "Verify"])
        let retry = Look.actionAccessibility(title: Text(verbatim: "Email"), action: KitWords.tryAgain)
        #expect(AccessibilityWords(retry).inputLabels == ["Email", "Try Again"])
        let applied = AppliedAccessibilityReading.values(in: Self.list())
        for status in VerificationList.Status.allCases {
            #expect(applied.contains(Look.statusAccessibility(status)), "where it stands: \(status)")
        }
        #expect(applied.count { $0 == verify } == 1)
        #expect(applied.count { $0 == retry } == 1)
        let verifiedOnly = VerificationList([Self.items[0]]) { _ in }
        #expect(!AppliedAccessibilityReading.values(in: verifiedOnly).contains { !$0.inputLabels.isEmpty })
    }

    /// A row that acts was a button VoiceOver activated by the system's own action: the tests couldn't reach it.
    @Test("Drawn, activating a row that acts starts its check as a tap does, with its kind; the others don't act")
    func activation() throws {
        let log = ComponentLog()
        var started: [VerificationKind] = []
        let drawn = DrawnAccessibility(Self.list { started.append($0) }.log(log.log))
        for names: [String?] in [["Phone number", "Verify"], ["Email", "Try Again"]] {
            try drawn.activate { AccessibilityWords($0).inputLabels == names }
        }
        #expect(started == [.phone, .email])
        #expect(log.written.filter { $0.level == .info } == [
            Written(.info, "verifyTapped kind=phone"),
            Written(.info, "verifyTapped kind=email")
        ])
        #expect(drawn.applied.count { $0.activation != nil } == 2, "a check verified or in review has nothing to do")
    }

    @Test(
        "The list draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        // Room round the list for the shadow the elevated family gives its card.
        try ComponentDirection.expectDraws(
            Self.list().padding(20),
            width: 400,
            height: 460,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A check's name in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            let email = VerificationList.Item(
                title,
                kind: .email,
                status: .failed,
                detail: Text(verbatim: "The link expired")
            )
            return VerificationList([email]) { _ in }
        }
    }

    @Test(
        "Every row, its status and its action stay inside the list on a narrow phone, up to the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            VerificationList(Self.items) { _ in },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
