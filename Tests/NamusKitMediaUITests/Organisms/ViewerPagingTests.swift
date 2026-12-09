import Testing
@testable import NamusKitMediaUI

@MainActor
@Suite("Paging through a viewer", .timeLimit(.minutes(1)))
struct ViewerPagingTests {
    let a = makeItem("a")
    let b = makeItem("b")
    let c = makeItem("c")

    @Test("It opens on the item asked for")
    func opens() {
        let viewer = ViewerHarness(items: [a, b, c], showing: b.id).model
        #expect(viewer.currentID == b.id)
        #expect(viewer.currentIndex == 1)
        #expect(viewer.currentItem == b)
        #expect(viewer.items == [a, b, c])
    }

    @Test("An item that isn't among the pages, or none, opens the first page")
    func opensFirst() {
        #expect(ViewerHarness(items: [a, b], showing: "zebra-gone").model.currentID == a.id)
        #expect(ViewerHarness(items: [a, b], showing: nil).model.currentID == a.id)
    }

    @Test("A viewer of no items shows no page and allows nothing")
    func empty() {
        let viewer = ViewerHarness(items: [], showing: a.id).model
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
        var copy = b
        copy.isOnDevice = true
        let viewer = ViewerHarness(items: [a, b, copy, c, a], showing: c.id).model
        #expect(viewer.items == [a, b, c])
        #expect(viewer.currentIndex == 2)
    }

    @Test("Setting the page to an item among them shows it; to anything else changes nothing")
    func setCurrent() {
        let viewer = ViewerHarness(items: [a, b, c]).model
        viewer.currentID = c.id
        #expect(viewer.currentIndex == 2)
        viewer.currentID = "zebra-gone"
        #expect(viewer.currentID == c.id)
        viewer.currentID = nil
        #expect(viewer.currentID == c.id)
    }

    @Test("Next and previous step one page, and stop at the ends")
    func nextAndPrevious() {
        let viewer = ViewerHarness(items: [a, b, c], showing: b.id).model
        viewer.showNext()
        #expect(viewer.currentID == c.id)
        viewer.showNext()
        #expect(viewer.currentID == c.id)
        viewer.showPrevious()
        viewer.showPrevious()
        #expect(viewer.currentID == a.id)
        viewer.showPrevious()
        #expect(viewer.currentID == a.id)
    }

    @Test("The state of an item that isn't among the pages is not started, with no size")
    func unknownItemState() {
        let viewer = ViewerHarness(items: [a]).model
        #expect(viewer.transferState(of: "zebra-gone") == .notStarted(byteCount: nil))
        #expect(viewer.transferState(of: a.id) == .notStarted(byteCount: 1_000))
    }
}
