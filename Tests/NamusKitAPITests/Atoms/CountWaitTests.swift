import NamusKitCoreTesting
import Testing

/// The doubles' waits for a count end when the waiting task is cancelled, as a suite's time limit cancels it: a count
/// that never comes then fails the test instead of holding the whole run.
@Suite(.timeLimit(.minutes(1))) struct CountWaitTests {
    @Test func aWaitForRequestsThatNeverComeEndsWhenItsTaskIsCancelled() async {
        let server = StubServer()
        let ended = Counter()
        let waiting = Task {
            await server.waitForRequests(1)
            ended.increment()
        }

        waiting.cancel()

        #expect(await eventually { ended.value == 1 })
    }

    @Test func aWaitForValuesThatNeverComeEndsWhenItsTaskIsCancelled() async {
        let recorder = Recorder<Int>()
        let ended = Counter()
        let waiting = Task {
            await recorder.waitForCount(1)
            ended.increment()
        }

        waiting.cancel()

        #expect(await eventually { ended.value == 1 })
    }

    @Test func aWaitForValuesEndsOnceTheyCome() async {
        let recorder = Recorder<Int>()
        let waiting = Task { await recorder.waitForCount(2) }

        recorder.append(1)
        recorder.append(2)
        await waiting.value

        #expect(recorder.all == [1, 2])
    }
}
