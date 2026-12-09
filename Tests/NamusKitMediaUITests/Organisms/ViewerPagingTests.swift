import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("Paging through a viewer", .timeLimit(.minutes(1)))
struct ViewerPagingTests {
    let first = makeItem("a")
    let second = makeItem("b")
    let third = makeItem("c")

    @Test("It opens on the item asked for")
    func opens() {
        let viewer = ViewerHarness(items: [first, second, third], showing: second.id).model
        #expect(viewer.currentID == second.id)
        #expect(viewer.currentIndex == 1)
        #expect(viewer.currentItem == second)
        #expect(viewer.items == [first, second, third])
    }

    @Test("An item that isn't among the pages, or none, opens the first page")
    func opensFirst() {
        #expect(ViewerHarness(items: [first, second], showing: "zebra-gone").model.currentID == first.id)
        #expect(ViewerHarness(items: [first, second], showing: nil).model.currentID == first.id)
    }

    @Test("A viewer of no items shows no page and allows nothing")
    func empty() {
        let viewer = ViewerHarness(items: [], showing: first.id).model
        #expect(viewer.currentID == nil)
        #expect(viewer.currentIndex == nil)
        #expect(viewer.currentItem == nil)
        for action in MediaAction.allCases {
            #expect(viewer.allows(action) == false)
            #expect(viewer.isRunning(action) == false)
        }
        viewer.showNext()
        viewer.showPrevious()
        #expect(viewer.currentID == nil)
    }

    @Test("An item that repeats another's identifier is left out, the first kept")
    func duplicates() {
        var copy = second
        copy.isOnDevice = true
        let viewer = ViewerHarness(items: [first, second, copy, third, first], showing: third.id).model
        #expect(viewer.items == [first, second, third])
        #expect(viewer.currentIndex == 2)
    }

    @Test("Setting the page to an item among them shows it; to anything else changes nothing")
    func setCurrent() {
        let viewer = ViewerHarness(items: [first, second, third]).model
        viewer.currentID = third.id
        #expect(viewer.currentIndex == 2)
        viewer.currentID = "zebra-gone"
        #expect(viewer.currentID == third.id)
        viewer.currentID = nil
        #expect(viewer.currentID == third.id)
    }

    @Test("Next and previous step one page, and stop at the ends")
    func nextAndPrevious() {
        let viewer = ViewerHarness(items: [first, second, third], showing: second.id).model
        viewer.showNext()
        #expect(viewer.currentID == third.id)
        viewer.showNext()
        #expect(viewer.currentID == third.id)
        viewer.showPrevious()
        viewer.showPrevious()
        #expect(viewer.currentID == first.id)
        viewer.showPrevious()
        #expect(viewer.currentID == first.id)
    }

    @Test("The state of an item that isn't among the pages is not started, with no size")
    func unknownItemState() {
        let viewer = ViewerHarness(items: [first]).model
        #expect(viewer.transferState(of: "zebra-gone") == .notStarted(byteCount: nil))
        #expect(viewer.transferState(of: first.id) == .notStarted(byteCount: 1_000))
    }
}
