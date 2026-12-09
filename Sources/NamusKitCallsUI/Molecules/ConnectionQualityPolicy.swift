/// How a call screen reads its connection: the quality a measurement shows, and how long a change must last before
/// the screen shows it.
///
/// A measurement is a reading of the round trip, the time a packet takes there and back, and the share of packets
/// lost. Its quality is:
///
/// | Quality | Round trip | Packets lost |
/// |---|---|---|
/// | ``ConnectionQuality/excellent`` | under 150 ms | under 1% |
/// | ``ConnectionQuality/good`` | under 250 ms | under 3% |
/// | ``ConnectionQuality/fair`` | up to 700 ms | up to 5%, and up to 1% over 400 ms |
/// | ``ConnectionQuality/poor`` | anything worse | |
///
/// A long round trip alone isn't poor: a call between continents can sit over 400 ms and sound clear, so it's poor only
/// past 700 ms, or past 400 ms with loss as well. A screen shows a new quality once ``readingsToSettle`` readings in a
/// row have differed from the one it shows, so one bad second neither shows a warning nor hides it.
///
/// ```swift
/// model.reportConnection(roundTrip: .milliseconds(320), packetLoss: 0.02, for: call.id)
/// ```
public struct ConnectionQualityPolicy: Sendable, Hashable {
    /// How many readings in a row must differ from the quality shown before the screen shows the newest; at least one.
    public var readingsToSettle: Int

    /// Creates a policy.
    ///
    /// - Parameter readingsToSettle: How many readings in a row a change takes to show; three by default, as a call
    ///   reads its connection about once a second.
    public init(readingsToSettle: Int = 3) {
        precondition(readingsToSettle >= 1, "A change takes at least one reading to show.")
        self.readingsToSettle = readingsToSettle
    }

    /// The quality of one measurement; nil when it measured nothing.
    ///
    /// - Parameters:
    ///   - roundTrip: The time a packet took there and back; nil when it wasn't measured.
    ///   - packetLoss: The share of packets lost, from 0 to 1; nil when it wasn't measured. Values outside the range
    ///     count as the nearest end.
    public func quality(roundTrip: Duration?, packetLoss: Double?) -> ConnectionQuality? {
        guard roundTrip != nil || packetLoss != nil else { return nil }
        let roundTrip = max(roundTrip ?? .zero, .zero)
        let loss = min(max(packetLoss ?? 0, 0), 1)
        if roundTrip > .milliseconds(700) || loss > 0.05 || (roundTrip > .milliseconds(400) && loss > 0.01) {
            return .poor
        }
        if roundTrip < .milliseconds(150), loss < 0.01 {
            return .excellent
        }
        if roundTrip < .milliseconds(250), loss < 0.03 {
            return .good
        }
        return .fair
    }
}

/// The quality a screen shows for one call, as readings come: the first shows at once, and a change once enough
/// readings in a row have differed from what shows.
struct QualitySettling: Sendable, Hashable {
    /// The quality the screen shows; nil before the first reading.
    private(set) var shown: ConnectionQuality?
    /// How many readings in a row have differed from ``shown``.
    private var differingReadings = 0

    /// Takes a reading, and returns whether the quality shown changed.
    mutating func add(_ reading: ConnectionQuality, readingsToSettle: Int) -> Bool {
        guard let shown else {
            self.shown = reading
            return true
        }
        guard reading != shown else {
            differingReadings = 0
            return false
        }
        differingReadings += 1
        guard differingReadings >= readingsToSettle else { return false }
        self.shown = reading
        differingReadings = 0
        return true
    }
}
