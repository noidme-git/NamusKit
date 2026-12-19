import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// One line naming where things go, which opens the app's place picker: the line's parts and colours in each status,
/// what VoiceOver reads, what a tap writes, and its order either way round.
@MainActor
struct LocationLineTests {
    static let place = "Deliver to Asha, Bengaluru 560001"

    /// A line with the app's words, in `status`, doing nothing when tapped.
    static func line(_ title: Text = Text(verbatim: place), status: LocationLine.Status = .set) -> LocationLine {
        LocationLine(title, status: status) {}
    }

    @Test("A tap writes what the line showed, at info, then opens the app's picker", arguments: [
        (LocationLine.Status.set, "set"),
        (.notSet, "notSet"),
        (.detecting, "detecting"),
        (.notServiceable, "notServiceable")
    ])
    func tap(status: LocationLine.Status, name: String) {
        let log = ComponentLog()
        let opened = Opened()
        LocationLine.tap(status, events: LocationLineEvents(log: log.log)) {
            opened.times += 1
            opened.entriesBefore = log.sink.entries.count
        }
        #expect(opened.times == 1)
        #expect(opened.entriesBefore == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped status=\(name)")])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.location-line" })
    }

    @Test("Drawing it writes nothing, and nothing it writes holds the place")
    func neverThePlace() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        _ = Stage(Self.line(Text(verbatim: appText), status: .notServiceable).log(log.log))
        #expect(log.sink.entries.isEmpty)
        LocationLine.tap(.notServiceable, events: LocationLineEvents(log: log.log)) {}
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    /// The pin, the chevron and the spinner say nothing the words don't.
    @Test("VoiceOver reads one button by the app's words, and \"In progress\" while it finds the place", arguments: [
        (LocationLine.Status.set, nil),
        (.notSet, nil),
        (.detecting, "In progress"),
        (.notServiceable, nil)
    ] as [(LocationLine.Status, String?)])
    func reading(status: LocationLine.Status, value: String?) throws {
        let line = LocationLineLook.accessibility(status)
        #expect(line.label == .own)
        #expect(!line.isHidden)
        #expect((line.minimumHitSide ?? 0) >= HitArea.minimumSize)
        #expect(line.englishValue == value)
        let applied = AppliedAccessibilityReading.values(in: Self.line(status: status))
        #expect(applied.contains(line))
        // The button's chrome reads it by its label, as the system does; the marks around the words are hidden.
        let read = applied.filter { !$0.isHidden }
        #expect(read.allSatisfy { $0 == line || $0 == ButtonChromeLook.labelAccessibility }, "\(read)")
        let hidesMarks = applied.contains { $0.isHidden }
        #expect(hidesMarks, "the marks around the words are hidden")
    }

    @Test("A place not set asks in the accent, one not served warns with a symbol of its own, the rest are plain")
    func looks() {
        #expect(LocationLineLook.text(.set).coloring == .primary)
        #expect(LocationLineLook.text(.detecting).coloring == .primary)
        #expect(LocationLineLook.text(.notSet).coloring == .tone(.accent))
        #expect(LocationLineLook.text(.notServiceable).coloring == .tone(.warning))
        #expect(LocationLineLook.mark(.set) == .symbol("mappin.and.ellipse", .neutral))
        #expect(LocationLineLook.mark(.notSet) == .symbol("mappin.and.ellipse", .tone(.accent)))
        #expect(LocationLineLook.mark(.detecting) == .spinner)
        // Not served shows by its shape too, not by its colour alone.
        #expect(LocationLineLook.mark(.notServiceable) == .symbol("exclamationmark.triangle.fill", .tone(.warning)))
    }

    @Test("The words are drawn in their status's colour", arguments: Theme.Family.allCases)
    func colours(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let words = Text(verbatim: "Kq3 Bengaluru")
        let tones = [(LocationLine.Status.notSet, palette.accent.text), (.notServiceable, palette.warning.text)]
        for (status, colour) in tones {
            let line = Self.line(words, status: status)
            let drawn = try ComponentDirection.draw(line, in: family, direction: .leftToRight)
            #expect(drawn.count(of: colour, inColumns: 0..<drawn.width) > 0, "\(family), \(status)")
            #expect(drawn.count(of: palette.primaryText, inColumns: 0..<drawn.width) == 0, "\(family), \(status)")
        }
        let set = try ComponentDirection.draw(Self.line(words), in: family, direction: .leftToRight)
        #expect(set.count(of: palette.primaryText, inColumns: 0..<set.width) > 0, "\(family)")
    }

    @Test(
        "The pin leads the words and the chevron follows them, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func order(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let line = Self.line(ComponentDirection.probe(ComponentDirection.red), status: .notSet).frame(width: 300)
        try ComponentDirection.expect(palette.accent.text, before: ComponentDirection.red, in: line, family: family,
                                      direction: direction)
        try ComponentDirection.expect(ComponentDirection.red, before: palette.icon, in: line, family: family,
                                      direction: direction)
    }

    @Test("The words take two lines, and as many as they need at accessibility text sizes")
    func lines() throws {
        let long = Text(verbatim: String(repeating: "Deliver to Asha, Bengaluru 560001. ", count: 8))
        func height(at textSize: DynamicTypeSize) throws -> Int {
            let line = Self.line(long).frame(width: 240).environment(\.dynamicTypeSize, textSize)
            return try ComponentDirection.draw(line, in: .glass, direction: .leftToRight).height
        }
        let short = try ComponentDirection.draw(Self.line().frame(width: 240), in: .glass, direction: .leftToRight)
        #expect(try height(at: .large) < short.height * 3)
        #expect(try height(at: .accessibility1) > height(at: .large))
    }

    @Test(
        "Its words in Hindi, Tamil and Telugu show whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            LocationLine(title, status: .notSet) {}
        }
    }
}

/// How often a line's action ran, and how many log entries were written before it last did.
@MainActor
private final class Opened {
    var times = 0
    var entriesBefore = 0
}
