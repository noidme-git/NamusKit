import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// A test's own wait on a double ends when the test is cancelled, as a suite's time limit cancels it, so a request, a
/// reload or a call that never comes fails the test instead of hanging the suite.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DoubleWaitTests {
    /// What a test waits on, each for something that never comes.
    enum Wait: CaseIterable, CustomTestStringConvertible {
        case backendsRequests, loaderRequests, loaderReloads, loaderEnd, heldCapabilityCalls, heldCalls

        var testDescription: String { "\(self)" }

        /// Waits as a test does, for what never comes.
        func wait() async {
            switch self {
            case .backendsRequests: await ScriptedBackends(answers: [:]).waitForRequests(to: "shop.addToCart", count: 1)
            case .loaderRequests: await ScriptedDataSources().waitForRequests(1)
            case .loaderReloads: await ScriptedDataSources().waitForReloads(1)
            case .loaderEnd: await ScriptedDataSources().waitForEnd(of: 0)
            case .heldCapabilityCalls: await CapabilityRecorder().waitUntilHeld(1)
            case .heldCalls: await HeldCalls<Void>().waitForArrivals(1)
            }
        }
    }

    @Test(arguments: Wait.allCases)
    func aWaitForWhatNeverComesEndsWhenCancelled(_ wait: Wait) async {
        let waiting = Task { await wait.wait() }
        waiting.cancel()
        #expect(await TestRun.ended(waiting))
    }
}
