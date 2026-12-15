import Testing
@testable import NamusKitRenderer

/// Every bound in ``RendererLimits`` can be tightened and never loosened: its standard value is the loosest this
/// version of the renderer allows. A count, a size or a time limit goes down, never up; a pace goes up, never down.
///
/// Each bound has one entry in ``counts``, ``timeLimits`` or ``paces``, so a bound added to ``RendererLimits`` without
/// an entry fails ``everyBoundIsListed()``.
@Suite struct RendererLimitsBoundsTests {
    /// The bounds that count, by name: their standard value is a ceiling.
    static let counts: [String: WritableKeyPath<RendererLimits, Int> & Sendable] = [
        "stackDepth": \.stackDepth, "presentationDepth": \.presentationDepth, "runDepth": \.runDepth,
        "actionsPerRun": \.actionsPerRun, "rowsPerList": \.rowsPerList, "wordsLength": \.wordsLength,
        "formatWidth": \.formatWidth, "keptStateBytes": \.keptStateBytes
    ]

    /// The bounds on how long the renderer waits, by name: their standard value is a ceiling.
    static let timeLimits: [String: WritableKeyPath<RendererLimits, Duration> & Sendable] = [
        "timePerRun": \.timePerRun, "capabilityTimeout": \.capabilityTimeout, "loadTimeout": \.loadTimeout
    ]

    /// The bounds on how often the renderer does something, by name: their standard value is a floor.
    static let paces: [String: WritableKeyPath<RendererLimits, Duration> & Sendable] = [
        "minimumSettingsRefresh": \.minimumSettingsRefresh, "sourceArgumentsDelay": \.sourceArgumentsDelay,
        "keptStateDelay": \.keptStateDelay, "repeatedLogInterval": \.repeatedLogInterval, "clockTick": \.clockTick
    ]

    @Test func everyBoundIsListed() {
        let declared = Set(Mirror(reflecting: RendererLimits.standard).children.compactMap(\.label))
        let listed = Set(Self.counts.keys).union(Self.timeLimits.keys).union(Self.paces.keys)
        #expect(declared == listed)
        #expect(Self.counts.count + Self.timeLimits.count + Self.paces.count == listed.count)
    }

    /// A count lowered holds what it's given, down to nothing, and goes back up as far as its ceiling.
    @Test(arguments: counts.keys.sorted())
    func aCountCanBeLoweredAndSetBackToItsCeiling(_ name: String) throws {
        let bound = try #require(Self.counts[name])
        let ceiling = RendererLimits.standard[keyPath: bound]
        var limits = RendererLimits.standard
        for value in [ceiling - 1, 1, 0, ceiling] {
            limits[keyPath: bound] = value
            #expect(limits[keyPath: bound] == value)
        }
        #expect(limits == RendererLimits.standard)
    }

    /// A time limit shortened holds what it's given, down to none, and goes back up as far as its ceiling.
    @Test(arguments: timeLimits.keys.sorted())
    func aTimeLimitCanBeShortenedAndSetBackToItsCeiling(_ name: String) throws {
        let bound = try #require(Self.timeLimits[name])
        let ceiling = RendererLimits.standard[keyPath: bound]
        var limits = RendererLimits.standard
        for value in [ceiling - .milliseconds(1), .seconds(1), .zero, ceiling] {
            limits[keyPath: bound] = value
            #expect(limits[keyPath: bound] == value)
        }
        #expect(limits == RendererLimits.standard)
    }

    /// A pace slowed holds what it's given, and goes back down as far as its floor.
    @Test(arguments: paces.keys.sorted())
    func aPaceCanBeSlowedAndSetBackToItsFloor(_ name: String) throws {
        let bound = try #require(Self.paces[name])
        let floor = RendererLimits.standard[keyPath: bound]
        var limits = RendererLimits.standard
        for value in [floor + .milliseconds(1), floor * 10, floor] {
            limits[keyPath: bound] = value
            #expect(limits[keyPath: bound] == value)
        }
        #expect(limits == RendererLimits.standard)
    }

    #if os(macOS)
    /// An app, a host or a test that raises a count past its ceiling stops, so no app can loosen a bound.
    @Test(arguments: counts.keys.sorted())
    func raisingACountPastItsCeilingStopsTheProgram(_ name: String) async {
        await #expect(processExitsWith: .failure) { [name] in
            guard let bound = RendererLimitsBoundsTests.counts[name] else { return }
            var limits = RendererLimits.standard
            limits[keyPath: bound] = RendererLimits.standard[keyPath: bound] + 1
        }
    }

    /// One that lengthens a time limit past its ceiling stops.
    @Test(arguments: timeLimits.keys.sorted())
    func lengtheningATimeLimitPastItsCeilingStopsTheProgram(_ name: String) async {
        await #expect(processExitsWith: .failure) { [name] in
            guard let bound = RendererLimitsBoundsTests.timeLimits[name] else { return }
            var limits = RendererLimits.standard
            limits[keyPath: bound] = RendererLimits.standard[keyPath: bound] + .milliseconds(1)
        }
    }

    /// One that quickens a pace past its floor stops.
    @Test(arguments: paces.keys.sorted())
    func quickeningAPacePastItsFloorStopsTheProgram(_ name: String) async {
        await #expect(processExitsWith: .failure) { [name] in
            guard let bound = RendererLimitsBoundsTests.paces[name] else { return }
            var limits = RendererLimits.standard
            limits[keyPath: bound] = RendererLimits.standard[keyPath: bound] - .milliseconds(1)
        }
    }
    #endif
}
