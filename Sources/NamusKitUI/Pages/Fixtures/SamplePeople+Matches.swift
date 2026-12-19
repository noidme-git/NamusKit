import Foundation

/// A match between the person using the app and someone in the deck: who, when the two matched, and what they've
/// written to each other since. A match with nothing written yet is new.
struct SampleMatch: Sendable, Equatable, Identifiable {
    /// The person matched with.
    let person: SampleProfile
    /// When the two matched.
    let matchedAt: Date
    /// What the two have written, oldest first; nothing yet for a new match.
    var messages: [SampleMessage] = []
    /// The first item the person using the app hasn't read; nil where they've read everything.
    var firstUnread: String?

    /// The match's identifier: the person's.
    var id: String {
        person.id
    }

    /// The match as a conversation, as its row shows it and as it opens.
    var chat: SampleChat {
        SampleChat(
            subject: .person(
                SampleContact(id: person.id, name: person.name, about: person.headline, presence: person.presence)
            ),
            messages: messages,
            firstUnread: firstUnread
        )
    }
}

extension SamplePeople {
    /// The person's matches at `now`: three new ones, matched two, nine and sixteen hours before; one from more than a
    /// day before that nobody wrote to; and four who've started talking, the newest half an hour before.
    static func matches(at now: Date) -> [SampleMatch] {
        let messages = SampleChats.Messages(now: now)
        return [
            SampleMatch(person: person("u103"), matchedAt: now.addingTimeInterval(-2 * hour)),
            SampleMatch(person: person("u107"), matchedAt: now.addingTimeInterval(-9 * hour)),
            SampleMatch(person: person("u110"), matchedAt: now.addingTimeInterval(-16 * hour)),
            SampleMatch(person: person("u108"), matchedAt: now.addingTimeInterval(-30 * hour)),
            SampleMatch(
                person: person("u102"),
                matchedAt: now.addingTimeInterval(-72 * hour),
                messages: [
                    messages.mine("k1", minutesAgo: 1_500, .text("What do you cook after sunset?"), .read),
                    messages.from("u102", "k2", minutesAgo: 32, .text("Mostly dal, and whatever the market had")),
                    messages.from("u102", "k3", minutesAgo: 30, .text("And you?"))
                ],
                firstUnread: "k2"
            ),
            SampleMatch(
                person: person("u105"),
                matchedAt: now.addingTimeInterval(-48 * hour),
                messages: [
                    messages.from("u105", "t1", minutesAgo: 300, .text("Do you make pottery too, or just admire it?")),
                    messages.mine("t2", minutesAgo: 180, .text("Only very wonky bowls so far"), .read)
                ]
            ),
            SampleMatch(
                person: person("u109"),
                matchedAt: now.addingTimeInterval(-70 * hour),
                messages: [
                    messages.mine("s1", minutesAgo: 1_700, .text("Which dessert wins the argument?"), .read),
                    messages.from("u109", "s2", minutesAgo: 1_400, .text("Kulfi, every time"))
                ]
            ),
            SampleMatch(
                person: person("u106"),
                matchedAt: now.addingTimeInterval(-96 * hour),
                messages: [
                    messages.from("u106", "i1", minutesAgo: 3_000, .text("How do you take your chai?")),
                    messages.mine("i2", minutesAgo: 2_900, .text("Strong, with ginger"), .delivered)
                ]
            )
        ]
    }

    /// A new match at `now` with an hour and a half left before it expires unanswered.
    static func expiringMatch(at now: Date) -> SampleMatch {
        SampleMatch(person: person("u104"), matchedAt: now.addingTimeInterval(-22.5 * hour))
    }

    /// An hour, in seconds.
    private static let hour: TimeInterval = 60 * 60
}
