import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMesh")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /mesh(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Mesh": "mesh",
        "BluetoothRadio": "mesh.bluetooth"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "MeshError": "A value: the error this kit throws, which the mesh logs as its case.",
        "InMemoryAirspace": "A stand-in for tests and previews: fakes don't log.",
        "InMemoryRadio": "A stand-in for tests and previews: fakes don't log."
    ]

    /// Branches that log but that no test here brings about. The Bluetooth radio's need Core Bluetooth and a device
    /// in range. A failed write and a writer stopped by a closing link race the radio's own task. A full queue, relays
    /// dropped to make room, more relays or held messages than the node keeps, a relay left to others by chance, an
    /// older announce and a peer left out for its neighbour's share are driven by the node's own tests of those limits
    /// and choices, which run without a log. Signing fails only with a broken key, and a link leads back to this device
    /// or carries its own announce only when the radio links the device to itself.
    static let undriven = [
        "mesh.bluetooth: every entry",
        "mesh: A write to <link> failed",
        "mesh: Stopped writing to <link>",
        "mesh: The queue on <link> is full: turned away a frame of this device's own",
        "mesh: Dropped relays waiting on <link>, to make room for a more urgent frame",
        "mesh: Dropped a relay: <count> wait already",
        "mesh: Dropped a relay on <count> full link(s)",
        "mesh: Dropped the oldest held message: more than <count> were held",
        "mesh: Left a relay to the other <count> neighbours, by chance",
        "mesh: Dropped an announce from <peer> older than the last one taken",
        "mesh: Left out a peer: its neighbour holds its share of the peers known",
        "mesh: Couldn't answer a link's challenge",
        "mesh: Couldn't sign an announce",
        "mesh: <link> leads back to this device",
        "mesh: Dropped this device's own announce, under an earlier peer ID"
    ]
}
