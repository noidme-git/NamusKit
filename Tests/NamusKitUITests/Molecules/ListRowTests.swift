import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ListRowAccessibilityTests {
    @Test("VoiceOver reads a row as one element: its words and trailing content in turn")
    func reading() {
        #expect(ListRow<EmptyView, Text, EmptyView>.accessibility == ViewAccessibility(element: .combined))
    }

    /// Every leading view was hidden, so a leading icon that meant something, or a control there, was lost.
    @Test("A row skips an avatar at its leading edge, whose name its title says, and reads a named icon there")
    func leadingContent() {
        let withAvatar = AppliedAccessibilityReading.values(in: ListRow(Text(verbatim: "Ada Lovelace")) {
            Avatar("Ada Lovelace")
        })
        #expect(withAvatar.contains(AvatarLook.accessibility(name: "Ada Lovelace", isNamedAround: true)))
        #expect(!withAvatar.contains(AvatarLook.accessibility(name: "Ada Lovelace")))
        let muted = Text(verbatim: "Muted")
        let withIcon = AppliedAccessibilityReading.values(in: ListRow(Text(verbatim: "Family")) {
            Icon(muted, systemImage: "bell.slash")
        })
        #expect(withIcon.contains(Icon(muted, systemImage: "bell.slash").accessibility))
        #expect(!Icon(muted, systemImage: "bell.slash").accessibility.isHidden)
        let hidden = withIcon.filter(\.isHidden)
        #expect(hidden.isEmpty, "nothing the row holds is hidden")
    }

    /// The leading content was read first, so a row with a named state icon read "Muted, Family".
    /// It checks the sort priority the row applies; the combined label VoiceOver reads can't be read off screen on the
    /// Mac, where SwiftUI builds no accessibility tree for a hosted view.
    @Test("A row asks VoiceOver for its title before its leading content: a lower sort priority on the leading content")
    func titleFirst() {
        let leading = ListRow<EmptyView, Text, EmptyView>.leadingAccessibility
        #expect(leading.sortPriority < ViewAccessibility().sortPriority)
        #expect(!leading.isHidden)
        #expect(leading.element == .asDrawn, "an icon there keeps its own words")
        let applied = AppliedAccessibilityReading.values(in: ListRow(Text(verbatim: "Family")) {
            Icon(Text(verbatim: "Muted"), systemImage: "bell.slash")
        })
        #expect(applied.contains(leading))
    }

    /// The subtitle took only a `Text`, so a row couldn't hold a time that stays current, and a page wrote one itself.
    @Test("A row holds a view under its title, such as a timestamp, read with the row as one element")
    func viewSubtitle() {
        let date = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        let locale = Locale(identifier: "en_IN")
        let applied = AppliedAccessibilityReading.values(
            in: ListRow(Text(verbatim: "Ada Lovelace"), subtitle: TimestampText(date))
                .environment(\.calendar, calendar)
                .environment(\.timeZone, utc)
                .environment(\.locale, locale)
        )
        let moment = TimestampMoment(date: date, now: date, calendar: calendar, timeZone: utc, locale: locale)
        #expect(applied.contains(TimestampFormat.accessibility(.relative, at: moment)))
        #expect(applied.contains(ListRow<EmptyView, TimestampText, EmptyView>.accessibility))
    }

    @Test("An avatar outside a row reads its name; inside one, or without a name, VoiceOver skips it")
    func avatarNamedAround() {
        #expect(!AvatarLook.accessibility(name: "Ada Lovelace").isHidden)
        #expect(AvatarLook.accessibility(name: "Ada Lovelace", isNamedAround: true).isHidden)
        #expect(AvatarLook.accessibility(name: "").isHidden)
    }
}
