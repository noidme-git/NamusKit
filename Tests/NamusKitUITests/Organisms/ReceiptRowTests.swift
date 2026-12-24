import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ReceiptRowTests {
    /// Monday, 30 November 2026, 00:53 UTC.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    static let calendar = Calendar(identifier: .gregorian)
    static let utc = TimeZone(identifier: "UTC") ?? .gmt

    @Test("VoiceOver reads one element: the status's word or the member's name, then the full date and time")
    func spokenWords() {
        let status = ReceiptRowLook.accessibility(
            subject: .status(.read),
            date: Self.moment,
            calendar: Self.calendar,
            timeZone: Self.utc
        )
        #expect(status.element == .ignoringParts)
        #expect(status.englishLabel == "Read")
        let spoken = Self.moment.formatted(
            TimestampFormat.spokenStyle(calendar: Self.calendar, timeZone: Self.utc).locale(Locale(identifier: "en_IN"))
        )
        #expect(status.englishValue == spoken)
        let member = ReceiptRowLook.accessibility(
            subject: .member(name: "Ada Lovelace", image: nil, colorSeed: nil),
            date: Self.moment,
            calendar: Self.calendar,
            timeZone: Self.utc
        )
        #expect(member.spokenGivenLabel == "Ada Lovelace")
        #expect(member.englishValue == spoken)
    }

    @Test("A member's name shows isolated from the words beside it, so a name in another direction keeps its order")
    func isolatesNames() {
        #expect(ReceiptRowLook.isolated("علي") == "\u{2068}علي\u{2069}")
        #expect(ReceiptRowLook.label(of: .status(.delivered)) == Text(DeliveryStatus.delivered.spokenName))
    }

    @Test("As drawn, the row applies its reading, in the calendar and zone around it")
    func drawnReading() {
        let row = ReceiptRow(.delivered, date: Self.moment)
            .environment(\.calendar, Self.calendar)
            .environment(\.timeZone, Self.utc)
            .environment(\.locale, Locale(identifier: "en_IN"))
        let expected = ReceiptRowLook.accessibility(
            subject: .status(.delivered),
            date: Self.moment,
            calendar: Self.calendar,
            timeZone: Self.utc
        )
        let applied = AppliedAccessibilityReading.values(in: row)
        #expect(applied.contains { AccessibilityWords($0) == AccessibilityWords(expected) })
    }

    @Test(
        "The mark or face, the label and the time draw inside the frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ReceiptRow(member: "Ada Lovelace", date: Self.moment),
            width: 280,
            height: 52,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A member's face leads and the time trails, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func faceLeads(family: Theme.Family, direction: LayoutDirection) throws {
        let face = try ComponentDirection.probeImage(ComponentDirection.red)
        // The time is the one part in the secondary text colour; the name is in the primary one.
        let time = family.theme.palette(for: .light).secondaryText
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: time,
            in: ReceiptRow(member: "Ada Lovelace", image: face, date: Self.moment).frame(width: 280),
            family: family,
            direction: direction
        )
    }

    @Test("A member's name in each script stacks over the time on a narrow phone at the largest text size",
          arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            ReceiptRow(member: sample.name, date: Self.moment),
            textSize: .accessibility5,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
