import Synchronization
import Testing
@testable import NamusKitNotifications

/// The signal that tells the system an event was handled: finished once, by whichever call comes first, which alone
/// notes why before anyone waiting hears.
@Suite(.timeLimit(.minutes(1)))
struct EventHandlingTests {
    @Test func onlyTheCallThatFinishesItRunsItsNote() {
        let handling = EventHandling()
        var notes: [String] = []
        #expect(handling.finish { notes.append("time limit") })
        #expect(handling.finish { notes.append("loop") } == false)
        #expect(notes == ["time limit"])
    }

    @Test func whoeverWaitsWakesOnlyAfterTheNote() async {
        let handling = EventHandling()
        let order = Mutex<[String]>([])
        let waiter = Task {
            await handling.wait()
            order.withLock { $0.append("woke") }
        }
        handling.finish { order.withLock { $0.append("noted") } }
        await waiter.value
        await handling.wait()
        #expect(order.withLock { $0 } == ["noted", "woke"])
    }
}
