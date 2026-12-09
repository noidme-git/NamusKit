import Foundation
import Testing
@testable import NamusKitUI

struct PresenceTests {
    @Test("Someone composing is online; someone active earlier, or hidden, isn't", arguments: [
        (Presence.online, true),
        (Presence.composing(.text), true),
        (Presence.composing(.audio), true),
        (Presence.composing(.media), true),
        (Presence.recentlyActive, false),
        (Presence.lastSeen(Date(timeIntervalSince1970: 1_000)), false),
        (Presence.hidden, false)
    ])
    func online(presence: Presence, isOnline: Bool) {
        #expect(presence.isOnline == isOnline)
    }

    @Test("Last seen at another time, or composing something else, is a change")
    func changes() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        #expect(Presence.lastSeen(earlier) != .lastSeen(earlier.addingTimeInterval(60)))
        #expect(Presence.composing(.text) != .composing(.audio))
        #expect(Presence.recentlyActive != .lastSeen(earlier))
    }
}
