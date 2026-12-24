import Foundation
import NamusKitUI
import SwiftUI

/// Made-up people, groups and conversations for the messenger's pages: the inbox, a conversation with one person and
/// one with a group, a call, the calls list and a conversation's info. Plain values; every name in it is invented,
/// given without a surname, and no person, phone number, address or web page in it is anyone's.
enum SampleChats {
    /// The moment the messenger's pages are drawn at in tests: the shop's, so every page's dates agree.
    static let moment = SampleShop.moment

    /// The language the samples' people write their messages in, as every made-up message is: English, as India
    /// writes it, so the text an offer's step goes with reads its rupees as they'd send it.
    static let writing = Locale(identifier: "en_IN")

    /// Everyone the person using the app writes to, and one stranger who isn't in their contacts.
    static let contacts: [SampleContact] = [
        SampleContact(id: "c101", name: "Priya", about: "At the book fair all week", presence: .online),
        SampleContact(id: "c102", name: "Farhan", about: "Out walking most weekends", presence: .recentlyActive),
        SampleContact(id: "c103", name: "Devika", about: "Photos first, questions later"),
        SampleContact(id: "c104", name: "Joseph", about: "Busy until Friday", hasPhoto: false),
        SampleContact(id: "c105", name: "Lakshmi", about: "Family first"),
        SampleContact(id: "c106", name: "Anita", about: "Recipes on request"),
        SampleContact(id: "c107", name: "Vikram", about: "Driving, call later", hasPhoto: false),
        SampleContact(id: "c108", name: "Neel", about: "Exploring the coast"),
        SampleContact(id: "c110", name: "Sameer", about: "Here for the fair", hasPhoto: false, isSaved: false)
    ]

    /// The groups the person using the app is in.
    static let groups: [SampleGroup] = [
        SampleGroup(
            id: "g201", name: "Weekend trek", about: "Walks most weekends; we pick the day in a poll",
            members: ["c102", "c101", "c103", "c104"], admins: ["c102"]
        ),
        SampleGroup(id: "g202", name: "Family", about: "Photos and news", members: ["c105", "c106"], admins: ["c105"]),
        SampleGroup(
            id: "g203", name: "Fair volunteers", about: "Notices for the fair's volunteers",
            members: ["c101", "c107", "c108"], admins: ["c101"]
        ),
        SampleGroup(id: "g204", name: "Old flatmates", about: "Since college", members: ["c108", "c107"], admins: [])
    ]

    /// The person with the identifier `id`.
    static func contact(_ id: String) -> SampleContact {
        contacts.first { $0.id == id } ?? contacts[0]
    }

    /// The group with the identifier `id`.
    static func group(_ id: String) -> SampleGroup {
        groups.first { $0.id == id } ?? groups[0]
    }

    /// The person the one-to-one pages are with, who shares a file, a place, a contact and more.
    static var featured: SampleContact {
        contact("c101")
    }

    /// The stall map's identifier, for a quote of it and its thumbnail.
    static let stallMap = "stall-map"

    /// The identifier of the fair pass the featured person sends to be seen once.
    static let fairPass = "fair-pass"

    /// Every sample photo's shape, width over height: an app passes each photo's own.
    static let photoShape = 4.0 / 3.0

    /// A voice message's levels, as its waveform draws them: the same for every sample message.
    static let voiceLevels = (0..<48).map { abs(sin(Double($0) / 3)) }

    /// Every conversation at `now`: those in the inbox, and those archived. The featured person's is as the inbox
    /// meets it, with three items unread.
    static func chats(at now: Date) -> [SampleChat] {
        let messages = Messages(now: now)
        return busy(messages) + quiet(messages) + archived(messages)
    }

    /// The conversation with the identifier `id` at `now`; the featured person's where there's none.
    static func chat(_ id: String, at now: Date) -> SampleChat {
        let chats = chats(at: now)
        return chats.first { $0.id == id } ?? chats[0]
    }

    /// The conversations with something going on: pinned, unread, typing, a draft, muted, read only.
    private static func busy(_ messages: Messages) -> [SampleChat] {
        [
            SampleChat(
                party: .person(featured),
                messages: messages.featured(upTo: "m14"),
                firstUnread: "m12",
                isPinned: true
            ),
            SampleChat(
                party: .group(group("g201")),
                messages: messages.trek,
                firstUnread: "g7",
                typing: "c104"
            ),
            SampleChat(
                party: .person(contact("c103")),
                messages: [
                    messages.from("c103", "d1", minutesAgo: 70, .text("Did the photos from the coast come through?")),
                    messages.mine("d2", minutesAgo: 62, .text("Thanks for the photos!"), .read)
                ],
                typing: "c103"
            ),
            SampleChat(
                party: .person(contact("c104")),
                messages: [messages.from("c104", "j1", minutesAgo: 180, .text("I've got the tent and the stove"))],
                draft: "Can you send the trail map"
            ),
            SampleChat(party: .group(group("g202")), messages: messages.family, firstUnread: "f2", isMuted: true),
            SampleChat(
                party: .group(group("g203")),
                messages: messages.volunteers,
                isReadOnly: true
            )
        ]
    }

    /// The conversations read and left: a voice message, a file marked unread, a photo, and a stranger's.
    private static func quiet(_ messages: Messages) -> [SampleChat] {
        [
            SampleChat(
                party: .person(contact("c106")),
                messages: [
                    messages.from("c106", "a1", minutesAgo: 1_210, .text("Did you record the recipe for me?")),
                    messages.mine("a2", minutesAgo: 1_150, .voice(length: .seconds(42)), .read)
                ]
            ),
            SampleChat(
                party: .person(contact("c107")),
                messages: [
                    messages.mine("v1", minutesAgo: 1_320, .text("Could you send me the itinerary?"), .read),
                    messages.from(
                        "c107", "v2", minutesAgo: 1_300,
                        .document(name: "Itinerary.pdf", detail: "PDF · 2 pages · 300 KB", transfer: .complete)
                    )
                ],
                isMarkedUnread: true
            ),
            SampleChat(
                party: .person(contact("c108")),
                messages: [
                    messages.from("c108", "n1", minutesAgo: 2_900, .text("How was the coast road?")),
                    messages.mine("n2", minutesAgo: 2_880, .photo("coast-road"), .delivered)
                ]
            ),
            SampleChat(party: .person(contact("c110")), messages: messages.stranger)
        ]
    }

    /// The conversations kept out of the inbox, in Archived.
    private static func archived(_ messages: Messages) -> [SampleChat] {
        [
            SampleChat(
                party: .group(group("g204")),
                messages: [messages.from("c108", "o1", minutesAgo: 14_400, .text("Reunion next year, same place?"))],
                isArchived: true
            ),
            SampleChat(
                party: .person(contact("c105")),
                messages: [messages.from("c105", "l1", minutesAgo: 8_700, .text("Call me when you're free"))],
                isArchived: true
            )
        ]
    }
}
