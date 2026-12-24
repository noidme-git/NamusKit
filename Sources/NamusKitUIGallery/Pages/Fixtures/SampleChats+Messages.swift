import Foundation
import NamusKitUI
import SwiftUI

extension SampleChats {
    /// The conversations' items at one moment, each dated back from it.
    struct Messages {
        /// The moment the items are dated back from.
        let now: Date

        /// An item `author` sent `minutesAgo` minutes before now.
        func from(_ author: String, _ id: String, minutesAgo: Double, _ content: SampleMessageContent)
            -> SampleMessage {
            SampleMessage(id: id, author: author, date: now.addingTimeInterval(-minutesAgo * 60), content: content)
        }

        /// An item the person using the app sent `minutesAgo` minutes before now, as far as `status`.
        func mine(_ id: String, minutesAgo: Double, _ content: SampleMessageContent, _ status: DeliveryStatus)
            -> SampleMessage {
            SampleMessage(
                id: id, author: nil, date: now.addingTimeInterval(-minutesAgo * 60), content: content, status: status
            )
        }

        /// The conversation with the featured person, every kind of item in it, up to the item `last`: yesterday's
        /// plans, then today's link, file, video, album, place, contact and photo to see once.
        func featured(upTo last: String) -> [SampleMessage] {
            let all = yesterday + today + featuredReplies
            guard let end = all.firstIndex(where: { $0.id == last }) else { return all }
            return Array(all[...end])
        }

        /// The person's own last three items to the featured person: sent, failed and still sending.
        var featuredReplies: [SampleMessage] {
            [
                mine("m15", minutesAgo: 5, .text("On my way"), .sent),
                mine("m16", minutesAgo: 4, .text("Sent from the metro, the signal comes and goes"), .failed),
                mine("m17", minutesAgo: 3, .text("Can you save me a seat?"), .pending)
            ]
        }

        private var yesterday: [SampleMessage] {
            var loved = mine("m2", minutesAgo: 778, .text("Yes! I'll bring the list"), .read)
            loved.reactions = [ReactionSummary(.emoji("❤️"), count: 1)]
            var map = from("c101", "m3", minutesAgo: 770, .photo(stallMap))
            map.flags = [.protected]
            return [
                from("c101", "m1", minutesAgo: 780, .text("Are you still coming to the book fair tomorrow?")),
                loved,
                map,
                from("c101", "m4", minutesAgo: 769, .text("Hall 4 has the old maps")),
                mine("m5", minutesAgo: 760, .voice(length: .seconds(18)), .read),
                from("c101", "m5b", minutesAgo: 750, .text("ठीक है, कल मिलते हैं"))
            ]
        }

        private var today: [SampleMessage] {
            let maps = SampleLink(
                address: "https://example.com/fair/maps",
                title: "Old maps of the coast",
                detail: "A small exhibition in Hall 4"
            )
            var reply = mine("m8", minutesAgo: 35, .text("Perfect, I'll meet you there"), .delivered)
            reply.replyTo = "m6"
            reply.flags = [.edited]
            var tip = from("c101", "m9", minutesAgo: 30, .text("Gates open at 10, and the first hour is quiet"))
            tip.forwarding = .once
            tip.reactions = [ReactionSummary(.emoji("👍"), count: 1, includesYou: true)]
            return [
                from("c101", "m6", minutesAgo: 40, .link("This is the one I meant: \(maps.address)", maps)),
                from(
                    "c101", "m7", minutesAgo: 39,
                    .document(
                        name: "Fair floor plan.pdf",
                        detail: "PDF · 4 pages · 1.2 MB",
                        transfer: .notStarted(byteCount: 1_200_000)
                    )
                ),
                reply,
                tip,
                from("c101", "m10", minutesAgo: 29, .video("hall-walk", length: .seconds(32), transfer: .transferring(
                    progress: 0.4
                ))),
                from("c101", "m11", minutesAgo: 28, .album(["stall-1", "stall-2", "stall-3", "stall-4"])),
                from("c101", "m12", minutesAgo: 20, .place(name: "North gate", address: "Fair grounds, Gate 2")),
                from("c101", "m13", minutesAgo: 19, .contact("c110")),
                from("c101", "m14", minutesAgo: 18, .viewOncePhoto(SampleChats.fairPass, isOpened: false))
            ]
        }

        /// The walking group's conversation: who's in, a poll for the day, a voice message, the answers, and today
        /// a live location, a reply to the person and a photo of the trail.
        var trek: [SampleMessage] {
            let poll = SamplePoll(question: "Which day works?", options: [
                .init(id: "saturday", title: "Saturday", votes: 2),
                .init(id: "sunday", title: "Sunday", votes: 1, isChosen: true)
            ])
            var answer = from("c102", "g8", minutesAgo: 10, .text("Sunday it is, then"))
            answer.replyTo = "g5"
            answer.reactions = [
                ReactionSummary(.emoji("👍"), count: 3, includesYou: true),
                ReactionSummary(.emoji("🎉"), count: 1)
            ]
            return [
                from("c102", "g1", minutesAgo: 840, .text("Who's in for the ridge walk this weekend?")),
                from("c102", "g2", minutesAgo: 839, .poll(poll)),
                from("c103", "g3", minutesAgo: 820, .text("Saturday please, I'm working on Sunday")),
                from("c104", "g4", minutesAgo: 810, .voice(length: .seconds(42))),
                mine("g5", minutesAgo: 800, .text("Sunday suits me better"), .read),
                from("c102", "g6", minutesAgo: 790, .text("بہت خوب")),
                from("c101", "g7", minutesAgo: 25, .liveLocation(
                    until: now.addingTimeInterval(45 * 60),
                    updated: now.addingTimeInterval(-2 * 60)
                )),
                answer,
                from("c103", "g9", minutesAgo: 8, .photo("trail-map"))
            ]
        }

        /// The family's conversation, four items unread.
        var family: [SampleMessage] {
            [
                mine("f1", minutesAgo: 400, .text("Landed safely"), .read),
                from("c105", "f2", minutesAgo: 320, .text("Good, eat something warm")),
                from("c106", "f3", minutesAgo: 315, .photo("family-lunch")),
                from("c106", "f4", minutesAgo: 314, .text("Sunday lunch, we missed you")),
                from("c105", "f5", minutesAgo: 300, .photo("garden"))
            ]
        }

        /// The volunteers' notices, which only the group's admin writes.
        var volunteers: [SampleMessage] {
            [
                from("c101", "w1", minutesAgo: 130, .text("Stalls open at 10. Please be at the north gate by 9:30.")),
                from("c101", "w2", minutesAgo: 129, .text("Lanyards are at the desk. Thank you all!"))
            ]
        }

        /// A stranger's first items: someone not in the person's contacts.
        var stranger: [SampleMessage] {
            [
                from("c110", "s1", minutesAgo: 15, .text("Hi, Priya gave me your number for the fair")),
                from("c110", "s2", minutesAgo: 14, .text("Is the stall next to yours still free on Tuesday?"))
            ]
        }
    }
}
