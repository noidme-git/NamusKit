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

    /// Whether `view`, a page's built view, gives its template a pull to refresh: a stored `refresh` that isn't nil.
    static func pullsToRefresh(_ view: Any) -> Bool {
        holds("refresh", in: view)
    }

    /// Whether `view`, a page's built view, stores an optional under `label` that isn't nil, such as the `refresh` or
    /// the `reset` a page gives its template, read off the view's value, as ``WebsiteGallery/shownWords(in:)`` reads
    /// its words; never through a class.
    static func holds(_ label: String, in view: Any) -> Bool {
        func search(_ value: Any, depth: Int) -> Bool {
            guard depth < 32 else { return false }
            let mirror = Mirror(reflecting: value)
            guard mirror.displayStyle != .class else { return false }
            return mirror.children.contains { child in
                if child.label == label {
                    let stored = Mirror(reflecting: child.value)
                    if stored.displayStyle == .optional, !stored.children.isEmpty {
                        return true
                    }
                }
                return search(child.value, depth: depth + 1)
            }
        }
        return search(view, depth: 0)
    }

    /// The identifiers of the images `view`, a page's built view, holds to load, read off the view's value as
    /// ``WebsiteGallery/shownWords(in:)`` reads its words; never through a class.
    static func imageIDs(in view: Any) -> Set<String> {
        var ids: Set<String> = []
        func collect(_ value: Any, depth: Int) {
            guard depth < 64 else { return }
            if let image = value as? ImageReference {
                ids.insert(image.id)
                return
            }
            let mirror = Mirror(reflecting: value)
            guard mirror.displayStyle != .class else { return }
            for child in mirror.children {
                collect(child.value, depth: depth + 1)
            }
        }
        collect(view, depth: 0)
        return ids
    }

    /// Every value of `type` stored in `view`, a page's built view, in the order its views hold them: what the page
    /// hands its parts, such as the access it gives a gallery, read off the view's value as ``imageIDs(in:)`` reads
    /// its images; never through a class, nor inside a value found.
    static func stored<Value>(_ type: Value.Type, in view: Any) -> [Value] {
        var found: [Value] = []
        func collect(_ value: Any, depth: Int) {
            guard depth < 64 else { return }
            if let match = value as? Value {
                found.append(match)
                return
            }
            let mirror = Mirror(reflecting: value)
            guard mirror.displayStyle != .class else { return }
            for child in mirror.children {
                collect(child.value, depth: depth + 1)
            }
        }
        collect(view, depth: 0)
        return found
    }

    /// Draws `drawn` again until `isDone`, letting the main actor run what the last action scheduled first, such as
    /// a row's task performing the action a person chose: at most 20 turns, so a change that never comes fails the
    /// test rather than holding it.
    static func settle(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
        for _ in 0..<20 where !isDone() {
            await Task.yield()
            drawn.redraw()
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

    /// The words the people's sample data shows of each person: name, city, work, education, mother tongue, their own
    /// words and interests, who made the profile, contact details, and every family and horoscope detail, kept back
    /// or not; and the viewer's member ID. Read off the fixtures, so a detail added there is checked too. None may
    /// reach a log.
    static var peopleWords: [String] {
        let people = SamplePeople.everyone.flatMap { person in
            let details = (person.familyFacts(access: .unlocked) + person.horoscopeFacts(access: .unlocked))
                .flatMap { WebsiteGallery.shownWords(in: $0.value) }
            let own = [person.name, person.city, person.work, person.education, person.motherTongue, person.headline]
            return own + person.interests + [person.createdBy, person.phone, person.email].compactMap(\.self) + details
        }
        return people + [SamplePeople.viewerID]
    }

    /// The words the messenger's sample data shows: people's names, numbers and own lines, groups and what they're
    /// for, what people wrote and left as drafts, their files, places, links and poll options, and their reactions.
    /// Read off the fixtures, so a word added there is checked too. None may reach a log.
    static var chatWords: [String] {
        let moment = SampleChats.moment
        let sample = SampleChats.Messages(now: moment)
        let chats = SampleChats.chats(at: moment)
        let messages = chats.flatMap(\.messages) + sample.featured(upTo: "") + sample.trek
        let drafts = chats.compactMap(\.draft) + ConversationState.allCases.map { ChatThread($0, now: moment).draft }
        let words = SampleChats.contacts.flatMap { [$0.name, $0.phone, $0.about] }
            + SampleChats.groups.flatMap { [$0.name, $0.about] }
            + messages.flatMap { shownWords(in: $0.content) + $0.reactions.map(\.id) }
            + drafts
        return words.filter { !$0.isEmpty }
    }

    /// The words an item's content shows besides its excerpt: a link's address, its host, its page's title and line;
    /// a place's address; a file's details; a poll's options.
    private static func shownWords(in content: SampleMessageContent) -> [String] {
        let excerpt = content.excerpt.map { [$0] } ?? []
        switch content {
        case .link(_, let link):
            return excerpt + [link.address, URL(string: link.address)?.host() ?? "", link.title, link.detail]
        case .place(_, let address):
            return excerpt + [address]
        case .document(_, let detail, _):
            return excerpt + [detail]
        case .poll(let poll):
            return excerpt + poll.options.map(\.title)
        default:
            return excerpt
        }
    }
}
