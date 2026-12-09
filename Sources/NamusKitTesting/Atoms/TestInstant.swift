/// A moment on a test clock: how far it is from the clock's start.
///
/// ``ManualClock`` and ``ImmediateClock`` both measure time this way, so a test can store, compare and print their
/// moments as plain durations.
public struct TestInstant: InstantProtocol, Sendable, Hashable, CustomStringConvertible {
    /// How far this moment is from the clock's start. Negative only on a clock a test moved back.
    public var offset: Duration

    /// The moment `offset` from the clock's start.
    ///
    /// - Parameter offset: How far the moment is from the clock's start.
    public init(offset: Duration) {
        self.offset = offset
    }

    /// The clock's start.
    public static let start = TestInstant(offset: .zero)

    /// The moment `duration` after this one, or before it for a negative duration.
    public func advanced(by duration: Duration) -> TestInstant {
        TestInstant(offset: offset + duration)
    }

    /// How long it is from this moment to `other`: negative when `other` is earlier.
    public func duration(to other: TestInstant) -> Duration {
        other.offset - offset
    }

    /// Whether `lhs` comes before `rhs`.
    public static func < (lhs: TestInstant, rhs: TestInstant) -> Bool {
        lhs.offset < rhs.offset
    }

    /// The offset from the clock's start, such as "+2.5 seconds".
    public var description: String {
        offset < .zero ? "\(offset)" : "+\(offset)"
    }
}

extension Duration {
    /// The duration as a `TimeInterval`, for moving a `Date` by it.
    var timeInterval: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
