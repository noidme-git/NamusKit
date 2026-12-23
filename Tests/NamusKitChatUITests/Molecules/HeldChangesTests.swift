import Foundation
import Testing
@testable import NamusKitChatUI

/// Changes held while older history is read lay over what the read brings: the latest change to a message wins.
struct HeldChangesTests {
    /// A page of read messages, "p0" oldest, ten seconds apart from 100.
    let page = (0..<3).map { incoming("Read \($0)", id: "p\($0)", at: 100 + 10 * Double($0), isRead: true) }

    @Test("A message saved again shows at its latest; one removed goes")
    func savesAndRemovals() {
        var held = HeldChanges()
        var edited = page[1]
        edited.body.text = "Edited"
        held.save(edited)
        held.remove([key("p2")])
        let result = held.applied(to: page, excluding: [], reachesStart: false)
        #expect(result.map(\.key.id) == [id("p0"), id("p1")])
        #expect(result[1].body.text == "Edited")
        #expect(held.count == 2)
    }

    @Test("The latest change wins: a save after a removal brings a message back, a removal after a save takes it out")
    func latestWins() {
        var held = HeldChanges()
        held.remove([key("p0")])
        held.save(page[0])
        held.save(page[1])
        held.remove([key("p1")])
        #expect(!held.isRemoved(key("p0")))
        #expect(held.latest(key("p0")) == page[0])
        #expect(held.isRemoved(key("p1")))
        #expect(held.latest(key("p1")) == nil)
        #expect(held.applied(to: page, excluding: [], reachesStart: false).map(\.key.id) == [id("p0"), id("p2")])
    }

    @Test("Another author's message with a read message's identifier doesn't replace it")
    func otherAuthor() {
        var held = HeldChanges()
        held.save(incoming("Ravi's", id: "p1", from: ravi, at: 110))
        #expect(held.applied(to: page[1]) == page[1])
    }

    @Test("Changes name one author's message: another's with its identifier stays as read, and arrives beside it")
    func otherAuthorsKeepTheirOwn() {
        var held = HeldChanges()
        held.remove([key("p1", from: ravi)])
        held.save(incoming("Ravi's", id: "p2", from: ravi, at: 125))
        let result = held.applied(to: page, excluding: [], reachesStart: false)
        #expect(result.map(\.key) == [page[0].key, page[1].key, page[2].key, key("p2", from: ravi)])
        #expect(!held.isRemoved(key("p1")))
        #expect(held.latest(key("p2")) == nil)
    }

    @Test("Of the messages saved with one identifier, the first in history is the one a reply quotes")
    func firstWithAnIdentifier() {
        var held = HeldChanges()
        held.save(incoming("Ravi's", id: "same", from: ravi, at: 120))
        held.save(incoming("Asha's", id: "same", from: asha, at: 110))
        held.save(incoming("Other", id: "other", at: 100))
        #expect(held.first(withID: id("same"))?.key == key("same", from: asha))
        #expect(held.first(withID: id("none")) == nil)
    }

    @Test("The first in history goes by history's dates, not by its author's clock")
    func firstByHistory() {
        var held = HeldChanges()
        held.save(incoming("Asha's", id: "same", from: asha, at: 110))
        held.save(incoming("Ravi's", id: "same", from: ravi, at: 90, inHistoryAt: 130))
        #expect(held.first(withID: id("same"))?.key == key("same", from: asha))
    }

    @Test("A message that arrived during the read shows in its place when the page's dates hold it")
    func arrivalWithinThePage() {
        var held = HeldChanges()
        held.save(incoming("Between", id: "between", at: 115))
        held.save(incoming("Same moment", id: "same", at: 100))
        held.save(incoming("Too old", id: "old", at: 50))
        let result = held.applied(to: page, excluding: [], reachesStart: false)
        #expect(result.map(\.key.id) == [id("p0"), id("same"), id("p1"), id("between"), id("p2")])
    }

    @Test("A message that arrived during the read goes by its place in history, not its author's clock")
    func arrivalByHistory() {
        var held = HeldChanges()
        // Sent "at 50" by a clock that ran behind, it came between "p1" and "p2".
        held.save(incoming("Slow clock", id: "slow", at: 50, inHistoryAt: 115))
        let result = held.applied(to: page, excluding: [], reachesStart: false)
        #expect(result.map(\.key.id) == [id("p0"), id("p1"), id("slow"), id("p2")])
    }

    @Test("Once the page reaches the conversation's start, an older arrival shows at the top")
    func arrivalAtTheStart() {
        var held = HeldChanges()
        held.save(incoming("Too old", id: "old", at: 50))
        let result = held.applied(to: page, excluding: [], reachesStart: true)
        #expect(result.first?.key.id == id("old"))
    }

    @Test("A message shown already isn't added again")
    func shownStaysOut() {
        var held = HeldChanges()
        held.save(incoming("Shown", id: "shown", at: 115))
        #expect(held.applied(to: page, excluding: [key("shown")], reachesStart: false).count == page.count)
    }

    @Test("A message the page holds that's shown already is left out, even when it changed during the read")
    func shownPageMessageStaysOut() {
        var held = HeldChanges()
        var edited = page[1]
        edited.body.text = "Edited"
        held.save(edited)
        let result = held.applied(to: page, excluding: [key("p1")], reachesStart: false)
        #expect(result.map(\.key.id) == [id("p0"), id("p2")])
    }

    @Test("An empty page adds arrivals only when it reaches the start")
    func emptyPage() {
        var held = HeldChanges()
        held.save(incoming("Late", id: "late", at: 5))
        #expect(held.applied(to: [], excluding: [], reachesStart: false).isEmpty)
        #expect(held.applied(to: [], excluding: [], reachesStart: true).map(\.key.id) == [id("late")])
    }
}
