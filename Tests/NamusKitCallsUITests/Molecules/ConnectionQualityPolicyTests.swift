import Testing
@testable import NamusKitCallsUI

@Suite("Reading a call's connection")
struct ConnectionQualityPolicyTests {
    let policy = ConnectionQualityPolicy()

    func quality(_ milliseconds: Int?, _ loss: Double?) -> ConnectionQuality? {
        policy.quality(roundTrip: milliseconds.map { .milliseconds($0) }, packetLoss: loss)
    }

    // MARK: Quality

    @Test("A reading that measured nothing has no quality")
    func nothingMeasured() {
        #expect(quality(nil, nil) == nil)
    }

    @Test("Short round trips without loss are excellent, then good, then fair")
    func tiers() {
        #expect(quality(100, 0) == .excellent)
        #expect(quality(149, 0.009) == .excellent)
        #expect(quality(150, 0) == .good)
        #expect(quality(100, 0.01) == .good)
        #expect(quality(249, 0.029) == .good)
        #expect(quality(250, 0) == .fair)
        #expect(quality(100, 0.03) == .fair)
        #expect(quality(700, 0) == .fair)
        #expect(quality(100, 0.05) == .fair)
    }

    @Test("A long round trip alone isn't poor until past 700 ms; past 400 ms with loss it is")
    func longRoundTrips() {
        #expect(quality(450, 0.01) == .fair)
        #expect(quality(450, 0.011) == .poor)
        #expect(quality(400, 0.04) == .fair)
        #expect(quality(701, 0) == .poor)
    }

    @Test("Loss past 5% is poor, whatever the round trip")
    func heavyLoss() {
        #expect(quality(20, 0.051) == .poor)
        #expect(quality(nil, 0.2) == .poor)
    }

    @Test("What wasn't measured counts as nothing lost or no delay; values out of range count as their nearest end")
    func missingAndOutOfRange() {
        #expect(quality(nil, 0) == .excellent)
        #expect(quality(100, nil) == .excellent)
        #expect(quality(-50, -0.5) == .excellent)
        #expect(quality(100, 7) == .poor)
    }

    @Test("Quality orders from poor to excellent, as bars from one to four; only poor is weak")
    func ordering() {
        #expect(ConnectionQuality.allCases.sorted() == [.poor, .fair, .good, .excellent])
        #expect(ConnectionQuality.allCases.map(\.bars) == [1, 2, 3, 4])
        #expect(ConnectionQuality.allCases.filter(\.isWeak) == [.poor])
    }

    // MARK: Settling

    /// Feeds `readings` to a new settling, one at a time: whether each changed the quality shown, and what shows after.
    func settle(
        _ readings: [ConnectionQuality],
        readingsToSettle: Int = 3
    ) -> (changes: [Bool], shown: ConnectionQuality?) {
        var settling = QualitySettling()
        let changes = readings.map { settling.add($0, readingsToSettle: readingsToSettle) }
        return (changes, settling.shown)
    }

    @Test("The first reading shows at once")
    func firstShows() {
        let result = settle([.fair])
        #expect(result.changes == [true])
        #expect(result.shown == .fair)
    }

    @Test("A change shows once enough readings in a row differ, as the newest")
    func changeSettles() {
        #expect(settle([.good, .poor, .fair]).changes == [true, false, false])
        #expect(settle([.good, .poor, .fair]).shown == .good)
        let result = settle([.good, .poor, .fair, .poor])
        #expect(result.changes == [true, false, false, true])
        #expect(result.shown == .poor)
    }

    @Test("A reading like the one shown starts the count again")
    func matchResets() {
        let result = settle([.good, .poor, .poor, .good, .poor, .poor])
        #expect(result.changes == [true, false, false, false, false, false])
        #expect(result.shown == .good)
        #expect(settle([.good, .poor, .poor, .good, .poor, .poor, .poor]).shown == .poor)
    }

    @Test("With one reading to settle, every change shows at once")
    func oneReading() {
        let result = settle([.good, .poor, .poor], readingsToSettle: 1)
        #expect(result.changes == [true, true, false])
        #expect(result.shown == .poor)
    }

    @Test("Three readings settle a change by default")
    func defaults() {
        #expect(ConnectionQualityPolicy().readingsToSettle == 3)
    }
}
