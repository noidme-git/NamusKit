import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ProfileSectionTests {
    static let city = Fact(id: "city", label: Text(verbatim: "City"), value: .shown(Text(verbatim: "Pune")))
    static let income = Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed)
    private typealias Look = ProfileSectionLook
    private typealias Written = LogCoverageTests.Written

    @Test("A section with nothing to say doesn't show")
    func empty() {
        #expect(Look.isEmpty(about: nil, facts: []))
        #expect(!Look.isEmpty(about: Text(verbatim: "Loves books"), facts: []))
        #expect(!Look.isEmpty(about: nil, facts: [Self.city]))
    }

    @Test("It offers to ask only where a fact is hidden and the app can ask, says Requested once asked, then goes")
    func request() {
        #expect(Look.request(facts: [Self.city, Self.income], access: .locked, canRequest: true) == .action)
        #expect(Look.request(facts: [Self.city, Self.income], access: .requested, canRequest: true) == .requested)
        #expect(Look.request(facts: [Self.city, Self.income], access: .unlocked, canRequest: true) == nil)
        #expect(Look.request(facts: [Self.city], access: .locked, canRequest: true) == nil, "nothing hidden")
        #expect(Look.request(facts: [Self.income], access: .locked, canRequest: false) == nil, "no way to ask")
        #expect(Look.hiddenCount([Self.city, Self.income, Self.income]) == 2)
    }

    @Test("The button asks for the details in the app's words or the kit's, and says Requested once asked")
    func words() {
        #expect(String(localized: Look.requestWords) == "Request Details")
        #expect(Look.requestTitle(.action, given: nil).spokenWords == "Request Details")
        #expect(Look.requestTitle(.action, given: Text(verbatim: "Ask for income")).spokenWords == "Ask for income")
        #expect(Look.requestTitle(.requested, given: Text(verbatim: "Ask for income")).spokenWords == "Requested")
    }

    @Test("A tap on the request is written at info with how many facts are hidden, never which")
    func tapped() {
        let log = ComponentLog()
        var asked = 0
        Look.requestTapped(hiddenCount: 1, events: ProfileSectionEvents(log: log.log)) { asked += 1 }
        #expect(asked == 1)
        #expect(log.written == [Written(.info, "requestTapped hidden=1")])
    }

    @Test("VoiceOver reads the title as a heading, then each fact as one element, a hidden one as Hidden")
    func accessibility() {
        let section = ProfileSection(Text(verbatim: "Family"), about: Text(verbatim: "Close-knit"), facts: [
            Self.city, Self.income
        ]) {}
        let applied = AppliedAccessibilityReading.values(in: section.frame(width: 360))
        #expect(applied.contains(SectionHeaderLook.titleAccessibility))
        #expect(applied.contains(FactRowLook.accessibility))
    }

    @Test(
        "It draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ProfileSection(Text(verbatim: "Family"), facts: [Self.city, Self.income]) {}.padding(20),
            width: 400,
            height: 320,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title, words and facts in each script show inside it on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ProfileSection(title, facts: [Self.city])
        }
        try ComponentScripts.expectInside(
            ProfileSection(
                Text(verbatim: sample.title),
                about: Text(verbatim: sample.label),
                facts: [
                    Fact(id: "x", label: Text(verbatim: sample.label), value: .shown(Text(verbatim: sample.title))),
                    Self.income
                ]
            ) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
