/// How a connected call is doing, read from its statistics: its path, round trip, bandwidth and audio lost each way.
///
/// ```swift
/// let quality = try await session.quality()
/// if let loss = quality.outgoingAudioLoss, loss > 15 { … }
/// ```
public struct CallQuality: Sendable, Hashable {
    /// The pair carrying the media, or nil while there's none.
    public var pair: CandidatePair?
    /// The time a packet takes there and back, on the pair in use.
    public var roundTrip: Duration?
    /// What the engine reckons this device can send, in bits a second.
    public var availableOutgoingBitrate: Int?
    /// The percentage of the other side's audio lost on its way here.
    public var incomingAudioLoss: Double?
    /// The percentage of this device's audio lost on its way there, as the other side last reported.
    public var outgoingAudioLoss: Double?
    /// The variation in when the other side's audio arrives.
    public var incomingAudioJitter: Duration?
    /// The bytes sent on the pair in use.
    public var bytesSent: Int
    /// The bytes received on the pair in use.
    public var bytesReceived: Int

    /// Creates a reading.
    public init(
        pair: CandidatePair? = nil,
        roundTrip: Duration? = nil,
        availableOutgoingBitrate: Int? = nil,
        incomingAudioLoss: Double? = nil,
        outgoingAudioLoss: Double? = nil,
        incomingAudioJitter: Duration? = nil,
        bytesSent: Int = 0,
        bytesReceived: Int = 0
    ) {
        self.pair = pair
        self.roundTrip = roundTrip
        self.availableOutgoingBitrate = availableOutgoingBitrate
        self.incomingAudioLoss = incomingAudioLoss
        self.outgoingAudioLoss = outgoingAudioLoss
        self.incomingAudioJitter = incomingAudioJitter
        self.bytesSent = bytesSent
        self.bytesReceived = bytesReceived
    }

    /// Reads a statistics report.
    ///
    /// The pair in use is the one a transport selected, else the nominated pair that succeeded, else the succeeded
    /// pair that received most. Values the report lacks stay nil, and a value out of range, such as a negative round
    /// trip, counts as missing.
    public init(statistics entries: [StatisticsEntry]) {
        var byID: [String: StatisticsEntry] = [:]
        for entry in entries where byID[entry.id] == nil {
            byID[entry.id] = entry
        }
        let pairEntry = Self.selectedPair(in: entries, byID: byID)
        self.init(
            pair: pairEntry.flatMap { Self.pair(of: $0, byID: byID) },
            roundTrip: pairEntry?.numbers["currentRoundTripTime"].flatMap(Self.duration(seconds:)),
            availableOutgoingBitrate: pairEntry?.numbers["availableOutgoingBitrate"].flatMap(Self.count),
            incomingAudioLoss: Self.incomingLoss(in: entries),
            outgoingAudioLoss: entries
                .first { $0.type == "remote-inbound-rtp" && $0.strings["kind"] == "audio" }?
                .numbers["fractionLost"]
                .flatMap { (0...1).contains($0) ? $0 * 100 : nil },
            incomingAudioJitter: Self.inboundAudio(in: entries)?.numbers["jitter"].flatMap(Self.duration(seconds:)),
            bytesSent: pairEntry?.numbers["bytesSent"].flatMap(Self.count) ?? 0,
            bytesReceived: pairEntry?.numbers["bytesReceived"].flatMap(Self.count) ?? 0
        )
    }

    private static func selectedPair(
        in entries: [StatisticsEntry],
        byID: [String: StatisticsEntry]
    ) -> StatisticsEntry? {
        let selected = entries
            .filter { $0.type == "transport" }
            .compactMap { $0.strings["selectedCandidatePairId"].flatMap { byID[$0] } }
            .first
        let succeeded = entries.filter { $0.type == "candidate-pair" && $0.strings["state"] == "succeeded" }
        return selected
            ?? succeeded.first { $0.numbers["nominated"] == 1 }
            ?? succeeded.max { ($0.numbers["bytesReceived"] ?? 0) < ($1.numbers["bytesReceived"] ?? 0) }
    }

    private static func pair(of entry: StatisticsEntry, byID: [String: StatisticsEntry]) -> CandidatePair? {
        guard let local = entry.strings["localCandidateId"].flatMap({ byID[$0] }),
              let remote = entry.strings["remoteCandidateId"].flatMap({ byID[$0] }),
              let localKind = kind(of: local), let remoteKind = kind(of: remote) else { return nil }
        let family = family(of: local) ?? family(of: remote)
        return CandidatePair(local: localKind, remote: remoteKind, addressFamily: family)
    }

    private static func kind(of entry: StatisticsEntry) -> ICECandidate.Kind? {
        switch entry.strings["candidateType"] {
        case "host": .host
        case "srflx": .serverReflexive
        case "prflx": .peerReflexive
        case "relay": .relay
        default: nil
        }
    }

    private static func family(of entry: StatisticsEntry) -> ICECandidate.AddressFamily? {
        (entry.strings["address"] ?? entry.strings["ip"]).flatMap(ICECandidate.family(of:))
    }

    private static func inboundAudio(in entries: [StatisticsEntry]) -> StatisticsEntry? {
        entries.first { $0.type == "inbound-rtp" && $0.strings["kind"] == "audio" }
    }

    private static func incomingLoss(in entries: [StatisticsEntry]) -> Double? {
        guard let inbound = inboundAudio(in: entries),
              let lost = inbound.numbers["packetsLost"], let received = inbound.numbers["packetsReceived"],
              received >= 0 else { return nil }
        let lostCount = max(lost, 0)
        let total = lostCount + received
        return total > 0 ? lostCount / total * 100 : nil
    }

    private static func duration(seconds: Double) -> Duration? {
        seconds.isFinite && seconds >= 0 ? .milliseconds(Int64((seconds * 1000).rounded())) : nil
    }

    private static func count(_ value: Double) -> Int? {
        value.isFinite && value >= 0 && value < Double(Int.max) ? Int(value) : nil
    }
}
