import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// A list that runs as its screen leaves never waits on the person, who has gone.
extension WaitBoundTests {
    // MARK: Lists leaving their screen

    /// A list that runs as its screen leaves, calling a capability that waits on the person.
    enum Leaving: CaseIterable, CustomTestStringConvertible {
        /// A tap whose list goes back from its screen, then pays, a capability that states no timeout, as it waits on
        /// the person reading the payment sheet. Actions may follow `navigate.back`.
        case afterBack
        /// A tap whose list dismisses its presented screen, then pays.
        case afterDismiss
        /// The screen's `disappear` list, which keeps a draft through a capability any event may run, that states no
        /// timeout, as it asks the person where to keep the draft.
        case disappearing

        var testDescription: String { "\(self)" }

        /// The capability the list calls, which runs one call at a time.
        var capability: QualifiedName { self == .disappearing ? "draft.keep" : "checkout.pay" }

        /// The button that calls the same capability from a screen still on a stack.
        var again: Effect { self == .disappearing ? .keep : .pay }

        /// Where the capability's calls are held.
        func calls(in held: Held) -> HeldCalls<Value> { self == .disappearing ? held.draft : held.personsWork }
    }

    /// A list that runs as its screen leaves never starts a wait on the person, who has gone: the action ends at once,
    /// cancelled, so its `catch` reads `cancelled` and its `finally` runs, and no call reaches the capability. A
    /// capability that runs one call at a time keeps no slot for it, so the next call, from a screen still on a stack,
    /// runs.
    @Test(arguments: Leaving.allCases)
    func aWaitOnThePersonNeverStartsInAListLeavingItsScreen(_ leaving: Leaving) async throws {
        let held = Held()
        defer { held.release() }
        let (run, session, buttons) = try await Self.start(held, presented: leaving == .afterDismiss)
        // The screen's own `disappear` runs once it has left every stack, as the view's does.
        if leaving == .disappearing { goBack(run) }
        let task = switch leaving {
        case .afterBack: run.start("tap", on: buttons[Effect.backThenPay.rawValue], in: session)
        case .afterDismiss: run.start("tap", on: buttons[Effect.dismissThenPay.rawValue], in: session)
        case .disappearing: run.runtime.runner.start(.disappear, of: session)
        }
        #expect(await run.ended(try #require(task)))
        #expect(leaving.calls(in: held).arrivals == 0)
        #expect(appState(run, "outcome") == .string("cancelled"))
        #expect(appState(run, "busy") == .bool(false))
        #expect(run.runtime.runner.runningExclusive.isEmpty)
        let cancelled = "\(leaving.capability) was cancelled: its screen has gone"
        #expect(run.entries("renderer.actions").contains { $0.level == .info && $0.message == cancelled })

        #expect(run.runtime.navigation.push(ScreenInstance(screen: "next")))
        let next = try await run.top()
        let button = try #require(try run.resolve(["children", String(leaving.again.rawValue)], in: next)).0
        let again = try #require(run.start("tap", on: button, in: next))
        await leaving.calls(in: held).waitForArrivals(1)
        leaving.calls(in: held).answer(.null)
        #expect(await run.ended(again))
        #expect(appState(run, "outcome") == .string("done"))
        #expect(!run.entries("renderer.actions").contains { $0.message == "Refused \(leaving.capability): busy" })
    }
}
