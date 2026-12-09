import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct TimeSlotTests {
    private let morning = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3 * 3_600)

    @Test("A window can be chosen until it's full")
    func bookable() {
        #expect(TimeSlot(id: "a", interval: morning).isBookable)
        #expect(TimeSlot(id: "b", interval: morning, availability: .limited(Text("2 left"))).isBookable)
        #expect(!TimeSlot(id: "c", interval: morning, availability: .full).isBookable)
    }

    @Test("A window is open and has no fee unless the app says otherwise")
    func defaults() {
        let slot = TimeSlot(id: "a", interval: morning)
        #expect(slot.availability == .available)
        #expect(slot.fee == nil)
    }
}
