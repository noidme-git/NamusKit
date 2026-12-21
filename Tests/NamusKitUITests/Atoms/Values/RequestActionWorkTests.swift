import Testing
@testable import NamusKitUI

struct RequestActionWorkTests {
    /// A request's row performed each tap at once, so a double tap asked the app twice.
    @Test("While the app works on an action, another tap starts nothing, until it ends")
    func oneAtATime() {
        var work = RequestActionWork()
        let first = work.start(.accept)
        let again = work.start(.accept)
        let other = work.start(.decline)
        #expect(first)
        #expect(!again, "a double tap")
        #expect(!other, "another of the request's actions")
        #expect(work.working == .accept)
        work.end(went: true)
        #expect(!work.isWorking)
        let next = work.start(.decline)
        #expect(next, "once it ended, the next tap starts")
        #expect(work.working == .decline)
    }

    @Test("A failure stands until another action starts or the request moves on")
    func failure() {
        var work = RequestActionWork()
        _ = work.start(.cancel)
        work.end(went: false)
        #expect(work.hasFailed)
        #expect(!work.isWorking, "the actions are offered again")
        _ = work.start(.cancel)
        #expect(!work.hasFailed, "trying again clears it")
        work.end(went: false)
        work.requestMoved()
        #expect(!work.hasFailed, "where the request stands now is the news")
    }
}
