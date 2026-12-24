import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The marks after the other person's name on a conversation's row: what was checked and one status, which give way
/// on a narrow line, the status's words first, and are read right after the name.
extension ThreadRowTests {
    static let topRated = Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill")

    /// A conversation with a checked person and a status whose words are a probe.
    static func marked(_ title: String) -> ThreadSummary {
        ThreadSummary(
            id: "marked",
            title: title,
            verifications: [.phone],
            highlight: Highlight(ComponentDirection.probe(ComponentDirection.red), systemImage: "star.fill"),
            lastItem: .init(excerpt: Text(verbatim: "Is it still available?"), date: date),
            unreadCount: 1
        )
    }

    @Test("A short name leaves room for the status's words; a long one gives them way, and both read them")
    func givesWay() throws {
        let short = Self.marked("Asha")
        let long = Self.marked(String(repeating: "Asha Rao ", count: 7))
        let red = ComponentDirection.red
        let shortRow = ThreadRow(short) {}.frame(width: 360)
        let longRow = ThreadRow(long) {}.frame(width: 360)
        #expect(try ComponentDirection.centre(of: red, in: shortRow, family: .solid, direction: .leftToRight) != nil)
        #expect(try ComponentDirection.centre(of: red, in: longRow, family: .solid, direction: .leftToRight) == nil)
        let reading = NameMarksLook.accessibility(short.verifications, highlight: short.highlight)
        #expect(AppliedAccessibilityReading.values(in: shortRow).contains(reading))
        #expect(AppliedAccessibilityReading.values(in: longRow).contains(reading), "what gave way is still read")
    }

    @Test("At the largest text size the row draws inside its frame with its marks")
    func marksStack() throws {
        var thread = Self.unread
        thread.verifications = [.phone, .identity]
        thread.highlight = Self.topRated
        try ComponentScripts.expectInside(ThreadRow(thread) {}, textSize: .accessibility5, width: 360)
    }

    @Test("The row reads the marks as one part right after the name")
    func marksReading() {
        var thread = Self.unread
        thread.verifications = [.phone, .phone]
        thread.highlight = Self.topRated
        let applied = AppliedAccessibilityReading.values(in: Self.row(thread))
        let marks = NameMarksLook.accessibility([.phone], highlight: Self.topRated)
        #expect(applied.contains(marks))
        #expect(AccessibilityWords(marks).label == "Phone verified, Top rated")
        #expect(!applied.contains(NameMarksLook.accessibility([.phone, .phone], highlight: Self.topRated)))
    }

    @Test(
        "With marks the row draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func marksDraw(family: Theme.Family, direction: LayoutDirection) throws {
        var thread = Self.unread
        thread.verifications = [.phone, .identity]
        thread.highlight = Self.topRated
        try ComponentDirection.expectDraws(
            ThreadRow(thread) {},
            width: 360,
            height: 80,
            family: family,
            direction: direction
        )
    }
}
