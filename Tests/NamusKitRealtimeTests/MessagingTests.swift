import Foundation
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

        var messages = harness.connection.messages.makeAsyncIterator()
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

        var messages = harness.connection.messages.makeAsyncIterator()
        #expect(await messages.next() == .text("before"))
        #expect(await messages.next() == .text("after"))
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
            await waitUntil { await harness.connection.waitingMessageCount == number }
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
        await harness.clock.waitForSleepers(1)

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
        await waitUntil { await harness.connection.waitingMessageCount == 1 }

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
        await waitUntil { await harness.connection.waitingMessageCount == 1 }

        await harness.connection.stop()
        await #expect(throws: RealtimeError.stopped) {
            try await sending.value
        }
    }

    // MARK: The queue's bound

    @Test func whenTheQueueIsFullANewMessageIsRefused() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.queueCapacity = 2
        configuration.overflowPolicy = .refuseNew
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        var sends: [Task<Void, any Error>] = []
        for number in 1...2 {
            sends.append(Task { try await harness.connection.send(.text("\(number)")) })
            await waitUntil { await harness.connection.waitingMessageCount == number }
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
        configuration.queueCapacity = 2
        configuration.overflowPolicy = .dropOldest
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        let oldest = Task { try await harness.connection.send(.text("1")) }
        await waitUntil { await harness.connection.waitingMessageCount == 1 }
        let middle = Task { try await harness.connection.send(.text("2")) }
        await waitUntil { await harness.connection.waitingMessageCount == 2 }

        let newest = Task { try await harness.connection.send(.text("3")) }
        await #expect(throws: RealtimeError.queueFull) {
            try await oldest.value
        }
        await waitUntil { await harness.connection.waitingMessageCount == 2 }
        socket.accept()
        try await middle.value
        try await newest.value
        #expect(socket.sentMessages == [.text("2"), .text("3")])
    }

    @Test func whileOpenTheQueueTakesEveryMessage() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.queueCapacity = 1
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()

        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...20 {
                group.addTask { try await harness.connection.send(.text("\(number)")) }
            }
            try await group.waitForAll()
        }
        #expect(socket.sentMessages.count == 20)
        #expect(Set(socket.sentMessages).count == 20)
    }
}
