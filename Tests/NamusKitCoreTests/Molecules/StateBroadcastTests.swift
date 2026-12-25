import NamusKitCoreTesting
import Testing
@testable import NamusKitCore

/// The state a service shares with its readers.
@Suite(.timeLimit(.minutes(1)))
struct StateBroadcastTests {
    @Test func aStreamStartsWithTheStateNowThenGetsEachChangeInOrder() async {
        let broadcast = StateBroadcast(1)
        var first = broadcast.makeStream().makeAsyncIterator()
        var second = broadcast.makeStream().makeAsyncIterator()
        broadcast.publish(2)
        broadcast.publish(3)
        for expected in [1, 2, 3] {
            #expect(await first.next() == expected)
            #expect(await second.next() == expected)
        }
        #expect(broadcast.state == 3)
    }

    @Test func publishingTheStateItHasHandsOutNothing() async {
        let broadcast = StateBroadcast(1)
        var updates = broadcast.makeStream().makeAsyncIterator()
        #expect(broadcast.publish(1) == nil)
        #expect(broadcast.publish(2) == 1)
        broadcast.finish()
        #expect(await updates.next() == 1)
        #expect(await updates.next() == 2)
        #expect(await updates.next() == nil)
    }

    @Test func aReaderThatFallsBehindKeepsTheNewestChanges() async {
        let broadcast = StateBroadcast(0)
        var updates = broadcast.makeStream().makeAsyncIterator()
        let last = broadcast.bufferSize * 2
        for state in 1...last {
            broadcast.publish(state)
        }
        broadcast.finish()
        var received: [Int] = []
        while let state = await updates.next() {
            received.append(state)
        }
        #expect(broadcast.bufferSize == 64)
        #expect(received == Array(last - broadcast.bufferSize + 1...last))
    }

    @Test func aBroadcastThatKeepsOneChangeHandsAReaderThatFallsBehindOnlyTheNewest() async {
        let broadcast = StateBroadcast(0, bufferingNewest: 1)
        var updates = broadcast.makeStream().makeAsyncIterator()
        for state in 1...5 {
            broadcast.publish(state)
        }
        broadcast.finish()
        #expect(await updates.next() == 5)
        #expect(await updates.next() == nil)
    }

    @Test func finishingEndsEveryStreamAndEveryLaterOneAfterItsFirstState() async {
        let broadcast = StateBroadcast(1)
        var before = broadcast.makeStream().makeAsyncIterator()
        broadcast.finish()
        var after = broadcast.makeStream().makeAsyncIterator()
        #expect(await before.next() == 1)
        #expect(await before.next() == nil)
        #expect(await after.next() == 1)
        #expect(await after.next() == nil)
        #expect(broadcast.watcherCount == 0)
    }

    @Test func aReleasedBroadcastEndsItsStreams() async {
        var broadcast: StateBroadcast<Int>? = StateBroadcast(1)
        let stream = broadcast?.makeStream()
        broadcast = nil
        var updates = stream?.makeAsyncIterator()
        #expect(await updates?.next() == 1)
        #expect(await updates?.next() == nil)
    }

    @Test func aWaitForWatchersReturnsOnceThatManyStreamsAreOpen() async {
        let broadcast = StateBroadcast(1)
        let first = broadcast.makeStream()
        await broadcast.waitForWatchers(count: 1)
        let waiting = Task { await broadcast.waitForWatchers(count: 2) }
        let second = broadcast.makeStream()
        await waiting.value
        #expect(broadcast.watcherCount == 2)
        _ = (first, second)
    }

    @Test func aWaitForWatchersEndsOnceTheBroadcastFinishes() async {
        let broadcast = StateBroadcast(1)
        // Whether it starts waiting before the broadcast finishes or after, no more streams can open: it returns.
        let waiting = Task { await broadcast.waitForWatchers(count: 1) }
        broadcast.finish()
        await waiting.value
        await broadcast.waitForWatchers(count: 2)
        #expect(broadcast.watcherCount == 0)
    }

    @Test func aDroppedStreamIsNoLongerCounted() {
        let broadcast = StateBroadcast(1)
        var stream: AsyncStream<Int>? = broadcast.makeStream()
        #expect(broadcast.watcherCount == 1)
        stream = nil
        #expect(stream == nil)
        #expect(broadcast.watcherCount == 0)
    }

    @Test func aReaderCanStopWhileAChangeIsHandedToIt() async {
        let broadcast = StateBroadcast(0)
        #expect(await readerStops(reading: broadcast.makeStream()) { broadcast.publish(1) })
        #expect(broadcast.watcherCount == 0)
    }
}
