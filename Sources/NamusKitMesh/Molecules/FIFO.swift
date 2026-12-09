/// A first-in, first-out queue that takes from the front without moving what's left each time.
///
/// Taking from the front leaves a dead slot behind. Once dead slots outnumber the elements left, and there are more
/// than a few, what's left is copied to storage of its own size, and an emptied queue lets its storage go. So a queue
/// that once held many elements doesn't keep that much storage while it holds a few: its storage stays within a small
/// multiple of what it holds, and each operation still takes constant time on average.
struct FIFO<Element: Sendable>: Sendable {
    /// How many dead slots may sit at the front before any copy, so a short queue doesn't copy all the time.
    private static var deadSlotAllowance: Int {
        32
    }

    private var elements: [Element] = []
    /// The index of the first element; the slots before it are dead.
    private var head = 0

    /// How many elements it holds.
    var count: Int {
        elements.count - head
    }

    /// Whether it holds no elements.
    var isEmpty: Bool {
        count == 0
    }

    /// The element that came first, or nil when it's empty.
    var first: Element? {
        head < elements.count ? elements[head] : nil
    }

    /// How many elements its storage has room for, the dead slots at the front included.
    var storageCapacity: Int {
        elements.capacity
    }

    /// Adds `element` at the back.
    mutating func append(_ element: Element) {
        elements.append(element)
    }

    /// Removes and returns the element that came first, or nil when it's empty.
    @discardableResult
    mutating func removeFirst() -> Element? {
        guard head < elements.count else { return nil }
        let element = elements[head]
        head += 1
        if head == elements.count {
            elements.removeAll()
            head = 0
        } else if head > Self.deadSlotAllowance, head > count {
            // A new array of what's left: removing in place would keep the old array's capacity.
            elements = Array(elements[head...])
            head = 0
        }
        return element
    }

    /// Removes the elements `shouldBeRemoved` picks, keeping the order of the rest.
    mutating func removeAll(where shouldBeRemoved: (Element) -> Bool) {
        elements = elements[head...].filter { !shouldBeRemoved($0) }
        head = 0
    }
}
