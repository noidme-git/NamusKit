import Foundation
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct MessagingTests {
    // MARK: Receiving

    @Test func messagesFromTheServerArriveInOrder() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        socket.deliver(.text("first"))
        socket.deliver(.binary(Data([0, 1, 2, 255])))
        socket.deliver(.text("third"))

        var messages = harness.connection.messages().makeAsyncIterator()
        #expect(await messages.next() == .text("first"))
        #expect(await messages.next() == .binary(Data([0, 1, 2, 255])))
        #expect(await messages.next() == .text("third"))
    }

    @Test func messagesKeepComingAcrossAReconnect() async throws {
        let harness = Harness()
        let first = try await harness.open()
        first.deliver(.text("before"))
        await harness.fail(first)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        second.deliver(.text("after"))

        var messages = harness.connection.messages().makeAsyncIterator()
        #expect(await messages.next() == .text("before"))
        #expect(await messages.next() == .text("after"))
    }

    @Test func aReaderThatStopsEndsOnlyItsOwnSequence() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        let stopped = Task {
            for await _ in harness.connection.messages() {}
        }
        #expect(await eventually { harness.connection.inbox.waitingReaderCount == 1 })
        stopped.cancel()
        await stopped.value

        socket.deliver(.text("after the first reader stopped"))
        var messages = harness.connection.messages().makeAsyncIterator()
        #expect(await messages.next() == .text("after the first reader stopped"))
        #expect(harness.connection.state == .open)
    }

    @Test func aMessageNoReaderTookWaitsForTheNextReader() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        var first = harness.connection.messages().makeAsyncIterator()
        socket.deliver(.text("one"))
        socket.deliver(.text("two"))
        #expect(await first.next() == .text("one"))

        var second = harness.connection.messages().makeAsyncIterator()
        #expect(await second.next() == .text("two"))
    }

    @Test func aReaderThatFallsBehindHoldsTheSocketBack() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.receiveQueueCapacity = 2
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        for number in 1...4 {
            socket.deliver(.text("\(number)"))
        }

        #expect(await eventually { harness.connection.inbox.isHoldingBackReceives })
        #expect(harness.connection.inbox.unreadCount == 2)
        var messages = harness.connection.messages().makeAsyncIterator()
        for number in 1...4 {
            #expect(await messages.next() == .text("\(number)"))
        }
    }

    // MARK: Sending

    @Test func aMessageSentWhileOpenIsWrittenAtOnce() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        try await harness.connection.send(.text("hello"))
        try await harness.connection.send(.binary(Data([7])))

        #expect(socket.sentMessages == [.text("hello"), .binary(Data([7]))])
    }

    @Test func sendingBeforeStartingThrowsStopped() async {
        let harness = Harness()
        await #expect(throws: RealtimeError.stopped) {
            try await harness.connection.send(.text("too early"))
        }
    }

    @Test func messagesSentWhileConnectingGoOutInOrderOnceOpen() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        var sends: [Task<Void, any Error>] = []
        for number in 1...3 {
            sends.append(Task { try await harness.connection.send(.text("\(number)")) })
            #expect(await eventually { await harness.connection.waitingMessageCount == number })
        }
        #expect(socket.sentMessages.isEmpty)

        socket.accept()
        for send in sends {
            try await send.value
        }
        #expect(socket.sentMessages == [.text("1"), .text("2"), .text("3")])
    }

    @Test func aMessageWhoseSocketFailsGoesOutOnTheNextSocket() async throws {
        let harness = Harness()
        let first = try await harness.open()
        first.fail(with: .connectionFailed(.networkConnectionLost))
        let sending = Task { try await harness.connection.send(.text("again")) }
        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)

        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        try await sending.value
        #expect(first.sentMessages.isEmpty)
        #expect(second.sentMessages == [.text("again")])
    }

    @Test func cancellingASendWhileItWaitsTakesItOutOfTheQueue() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        let sending = Task { try await harness.connection.send(.text("never mind")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        sending.cancel()
        await #expect(throws: RealtimeError.cancelled) {
            try await sending.value
        }
        #expect(await harness.connection.waitingMessageCount == 0)
        socket.accept()
        await harness.connection.waitUntil(.open)
        try await harness.connection.send(.text("next"))
        #expect(socket.sentMessages == [.text("next")])
    }

    @Test func stoppingFailsTheMessagesStillWaiting() async throws {
        let harness = Harness()
        await harness.connection.start()
        _ = try await harness.server.nextSocket()
        let sending = Task { try await harness.connection.send(.text("waiting")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        await harness.connection.stop()
        await #expect(throws: RealtimeError.stopped) {
            try await sending.value
        }
    }

    // MARK: The queue's bound

    @Test func whenTheQueueIsFullANewMessageIsRefused() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.sendQueueCapacity = 2
        configuration.overflowPolicy = .refuseNew
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        var sends: [Task<Void, any Error>] = []
        for number in 1...2 {
            sends.append(Task { try await harness.connection.send(.text("\(number)")) })
            #expect(await eventually { await harness.connection.waitingMessageCount == number })
        }

        await #expect(throws: RealtimeError.queueFull) {
            try await harness.connection.send(.text("3"))
        }
        socket.accept()
        for send in sends {
            try await send.value
        }
        #expect(socket.sentMessages == [.text("1"), .text("2")])
    }

    @Test func whenTheQueueIsFullTheOldestMessageIsDropped() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.sendQueueCapacity = 2
        configuration.overflowPolicy = .dropOldest
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        let oldest = Task { try await harness.connection.send(.text("1")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })
        let middle = Task { try await harness.connection.send(.text("2")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 2 })

        let newest = Task { try await harness.connection.send(.text("3")) }
        await #expect(throws: RealtimeError.queueFull) {
            try await oldest.value
        }
        #expect(await eventually { await harness.connection.waitingMessageCount == 2 })
        socket.accept()
        try await middle.value
        try await newest.value
        #expect(socket.sentMessages == [.text("2"), .text("3")])
    }

    @Test func theQueuesBoundAppliesWhileOpenToo() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.sendQueueCapacity = 1
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        socket.setHoldsSends(true)
        let writing = Task { try await harness.connection.send(.text("1")) }
        #expect(try await socket.nextHeldSend() == .text("1"))
        let waiting = Task { try await harness.connection.send(.text("2")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        await #expect(throws: RealtimeError.queueFull) {
            try await harness.connection.send(.text("3"))
        }
        socket.setHoldsSends(false)
        try await writing.value
        try await waiting.value
        #expect(socket.sentMessages == [.text("1"), .text("2")])
    }
}
