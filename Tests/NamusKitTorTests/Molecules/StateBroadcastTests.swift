@testable import NamusKitTor
import Testing

/// The value a client shares with its readers.
@Suite(.timeLimit(.minutes(1)))
struct StateBroadcastTests {
    @Test func aStreamStartsWithTheCurrentValueThenGetsEachChange() async {
        let broadcast = StateBroadcast(1)
        var iterator = broadcast.makeStream().makeAsyncIterator()
        broadcast.set(2)
        broadcast.set(3)
        #expect(await iterator.next() == 1)
        #expect(await iterator.next() == 2)
        #expect(await iterator.next() == 3)
    }

    @Test func settingTheSameValueHandsOutNothing() async {
        let broadcast = StateBroadcast(1)
        var iterator = broadcast.makeStream().makeAsyncIterator()
        #expect(broadcast.set(1) == nil)
        #expect(broadcast.set(2) == 1)
        #expect(await iterator.next() == 1)
        #expect(await iterator.next() == 2)
    }

    @Test func aReaderThatFallsBehindKeepsTheNewestValues() async {
        let broadcast = StateBroadcast(0)
        var iterator = broadcast.makeStream().makeAsyncIterator()
        let last = StateBroadcast<Int>.bufferSize * 2
        for value in 1...last {
            broadcast.set(value)
        }
        var received: [Int] = []
        for _ in 0..<StateBroadcast<Int>.bufferSize {
            if let value = await iterator.next() {
                received.append(value)
            }
        }
        #expect(received.last == last)
        #expect(received.count == StateBroadcast<Int>.bufferSize)
    }

    @Test func aDroppedBroadcastEndsItsStreams() async {
        var broadcast: StateBroadcast<Int>? = StateBroadcast(1)
        let stream = broadcast?.makeStream()
        broadcast = nil
        var iterator = stream?.makeAsyncIterator()
        #expect(await iterator?.next() == 1)
        #expect(await iterator?.next() == nil)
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

    @Test func aDroppedStreamIsNoLongerCounted() {
        let broadcast = StateBroadcast(1)
        var stream: AsyncStream<Int>? = broadcast.makeStream()
        #expect(broadcast.watcherCount == 1)
        stream = nil
        #expect(stream == nil)
        #expect(broadcast.watcherCount == 0)
    }
}
