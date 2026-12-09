@testable import NamusKitMesh
import Testing

/// The queue the seen set keeps its keys in: first in, first out, and storage that shrinks as it empties.
@Suite struct FIFOTests {
    @Test func elementsLeaveInTheOrderTheyCame() {
        var queue = FIFO<Int>()
        for value in 0 ..< 100 {
            queue.append(value)
        }
        var taken: [Int] = []
        while let value = queue.removeFirst() {
            taken.append(value)
        }
        #expect(taken == Array(0 ..< 100))
        #expect(queue.isEmpty)
        #expect(queue.first == nil)
    }

    @Test func aQueueThatHeldManyKeepsLittleStorageOnceFewAreLeft() {
        var queue = FIFO<Int>()
        for value in 0 ..< 10_000 {
            queue.append(value)
        }
        var taken: [Int] = []
        for _ in 0 ..< 9_999 {
            taken.append(queue.removeFirst() ?? -1)
        }
        #expect(taken == Array(0 ..< 9_999))
        #expect(queue.count == 1)
        #expect(queue.first == 9_999)
        #expect(queue.storageCapacity <= 64, "not the room 10,000 elements needed")
    }

    @Test func anEmptiedQueueLetsItsStorageGo() {
        var queue = FIFO<Int>()
        for value in 0 ..< 1_000 {
            queue.append(value)
        }
        while queue.removeFirst() != nil {}
        #expect(queue.storageCapacity == 0)
    }

    @Test func storageStaysWithinAMultipleOfWhatItHoldsAsElementsComeAndGo() {
        var queue = FIFO<Int>()
        for value in 0 ..< 5_000 {
            queue.append(value)
        }
        // A steady stream: one in, one out, a hundred held.
        for value in 5_000 ..< 50_000 {
            queue.append(value)
            queue.removeFirst()
            if queue.count > 100 {
                queue.removeFirst()
            }
        }
        #expect(queue.count == 100)
        #expect(queue.first == 49_900)
        #expect(queue.storageCapacity <= 1_000, "not the room the first 5,000 needed")
    }

    @Test func removingSomeKeepsTheOrderOfTheRest() {
        var queue = FIFO<Int>()
        for value in 0 ..< 10 {
            queue.append(value)
        }
        queue.removeFirst()
        queue.removeFirst()
        queue.removeAll { $0.isMultiple(of: 2) }
        #expect(queue.count == 4)
        var taken: [Int] = []
        while let value = queue.removeFirst() {
            taken.append(value)
        }
        #expect(taken == [3, 5, 7, 9])
    }
}
