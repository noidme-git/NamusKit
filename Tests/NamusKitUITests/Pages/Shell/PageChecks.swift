import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The checks every page's tests make: what a page writes when it's drawn and taken away, that no entry carries the
/// page's own words, and that it draws inside a phone's screen in both directions, at the default text size and the
/// largest.
@MainActor
enum PageChecks {
    /// A phone's width, in points.
    static let width: CGFloat = 390
    /// A phone's height, in points.
    static let height: CGFloat = 640
    /// A height, in points, at which a page's every section is built: the templates build their sections only as
    /// they come near the screen, so a check of what a section far down applies draws the page this tall.
    static let wholeHeight: CGFloat = 4_000

    /// Every entry `page` writes when it's drawn a phone's size at `textSize` under a log, then taken away.
    static func entries(of page: some View, textSize: DynamicTypeSize = .large) -> [LogEntry] {
        let log = ComponentLog()
        func drawn(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                page.frame(width: width, height: height)
            }
            .environment(\.dynamicTypeSize, textSize)
            .log(log.log)
        }
        let stage = Stage(drawn(isShown: true))
        stage.show(drawn(isShown: false))
        return log.sink.entries
    }

    /// What `entries` wrote under `category`, as level and message.
    static func written(_ entries: [LogEntry], in category: String) -> [LogCoverageTests.Written] {
        entries.filter { $0.category == category }.map(LogCoverageTests.Written.init)
    }

    /// Checks that each entry is shaped as the kit's are and carries none of `words`: the page's names, amounts and
    /// codes, which a log must never hold.
    static func expectNothingPrivate(
        in entries: [LogEntry],
        hiding words: [String],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(!entries.isEmpty, "the page wrote nothing to check", sourceLocation: sourceLocation)
        for entry in entries {
            #expect(LogCoverageTests.hasEntryShape(entry.message), "\(entry.message)", sourceLocation: sourceLocation)
            for word in words where entry.message.contains(word) {
                Issue.record("\(entry.category) wrote \"\(word)\": \(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    /// The text sizes every page is drawn at: the default, and the largest of the accessibility sizes.
    static let textSizes: [DynamicTypeSize] = [.large, .accessibility5]

    /// Checks that `page` draws something, and only inside a phone's screen, in `family`, in both directions, at each
    /// of ``textSizes``. Where `largestText` is given, the page is known to spill out of the screen at the largest
    /// size, for that reason, and the drawing at that size is recorded as a known issue.
    static func expectDraws(
        _ page: some View,
        in family: Theme.Family = .solid,
        largestText knownIssue: Comment? = nil,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        for textSize in textSizes {
            if textSize.isAccessibilitySize, let knownIssue {
                withKnownIssue(knownIssue, sourceLocation: sourceLocation) {
                    try expectDraws(page, in: family, at: textSize, sourceLocation: sourceLocation)
                }
            } else {
                try expectDraws(page, in: family, at: textSize, sourceLocation: sourceLocation)
            }
        }
    }

    /// Checks that `page` draws something, and only inside a phone's screen, in `family`, in both directions, at
    /// `textSize`, which each failure names.
    private static func expectDraws(
        _ page: some View,
        in family: Theme.Family,
        at textSize: DynamicTypeSize,
        sourceLocation: SourceLocation
    ) throws {
        let screen = PixelFrame(left: 8, top: 8, width: Int(width), height: Int(height)).scaled(by: 2)
        for direction in ComponentDirection.directions {
            let pixels = try ComponentDirection.draw(
                page.environment(\.dynamicTypeSize, textSize).frame(width: width, height: height),
                in: family,
                direction: direction
            )
            let drawn = "\(family), \(direction), \(textSize)"
            #expect(pixels.isVisible(inside: screen), "\(drawn)", sourceLocation: sourceLocation)
            #expect(!pixels.isVisible(outside: screen), "\(drawn)", sourceLocation: sourceLocation)
        }
    }

    /// The words the shop's sample data shows: names, addresses, phone numbers, codes and amounts. None may reach a
    /// log.
    static var shopWords: [String] {
        SampleShop.products.map(\.name)
            + SampleShop.addresses.flatMap { [$0.recipientName, $0.phoneNumber, $0.postalCode] + $0.lines }
            + [SampleShop.orderNumber, SampleShop.couponCode, "₹"]
    }

    /// The words the people's sample data shows: names, cities, work, a person's own words, contact details, family
    /// and horoscope details, and the viewer's member ID. None may reach a log.
    static var peopleWords: [String] {
        SamplePeople.everyone.flatMap { [$0.name, $0.city, $0.work, $0.headline, $0.phone, $0.email] }
            + [SamplePeople.viewerID, "Thrissur", "Rohini", "Taurus"]
    }

    /// The words the messenger's sample data shows: names and numbers, groups, what people wrote, their files, places,
    /// links and poll options, and their reactions. None may reach a log.
    static var chatWords: [String] {
        let messages = SampleChats.chats(at: SampleChats.moment).flatMap(\.messages)
            + SampleChats.Messages(now: SampleChats.moment).featuredReplies
        return SampleChats.contacts.flatMap { [$0.name, $0.phone] }
            + SampleChats.groups.map(\.name)
            + messages.compactMap(\.content.excerpt)
            + ["example.com", "Old maps of the coast", "Fair grounds, Gate 2", "Saturday", "Sunday", "👍", "🎉", "❤️"]
    }
}
