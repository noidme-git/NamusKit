/// Writes a call's ``CodecPreferences`` into its offers and answers, and reads what the other side's say.
///
/// Opus's format parameters in a description say how its side wants to hear audio, so the other side sends that way.
/// In this device's own descriptions (``tunedLocal(_:)``) the tuner adds, without changing a parameter that's set:
/// - in-band FEC (`useinbandfec=1`): each packet also carries a rough copy of the one before;
/// - DTX (`usedtx=1`): one small packet every 400 ms in silence;
/// - the tier's packet time (`a=ptime` and Opus's `minptime`) when it's longer than 20 ms, and its most
///   (`a=maxptime`);
/// - Opus listed before redundant audio (RED) when the tier sends none;
/// - the device's ``CodecFeature``s, as `x-` parameters, which a peer that doesn't know them ignores.
///
/// A description from the other side is tuned the same way, without the features, before it's set
/// (``tunedRemote(_:)``): an engine sends the way the other side's description asks, so this way it sends no more than
/// this device's tier allows either. Its `a=maxptime` is only ever lowered, to the tier's most: the other side said it
/// takes no longer packets, so neither its packet time nor its `minptime` goes past it.
public struct DescriptionTuner: Sendable, Hashable {
    /// The preferences written into descriptions.
    public var preferences: CodecPreferences

    /// Packets no longer than this need no `a=ptime`.
    static let defaultPacketTime = 20

    /// Creates a tuner.
    public init(preferences: CodecPreferences) {
        self.preferences = preferences
    }

    /// This device's own offer or answer, with its preferences and features.
    public func tunedLocal(_ description: SessionDescription) -> SessionDescription {
        tuned(description, features: preferences.features.map(\.formatParameter).sorted(), isRemote: false)
    }

    /// An offer or answer from the other side, with this device's preferences, before it's set.
    public func tunedRemote(_ description: SessionDescription) -> SessionDescription {
        tuned(description, features: [], isRemote: true)
    }

    /// The features both sides said: this device's ``CodecPreferences/features`` that the other side's description
    /// carries on an Opus format line.
    public func negotiatedFeatures(in remote: SessionDescription) -> Set<CodecFeature> {
        let document = SDPLines(remote.sdp)
        let said = Set(document.payloadTypes("opus").flatMap { type in
            (document.formatParameters(of: type) ?? []).map { $0.lowercased() }
        })
        return preferences.features.filter { said.contains($0.formatParameter) }
    }

    /// How this device's voice goes out to the side whose description is `remote`.
    public func audioEncoding(for remote: SessionDescription) -> AudioEncoding {
        preferences.audioEncoding(
            negotiatedFeatures: negotiatedFeatures(in: remote),
            peerTakesRedundantAudio: Self.listsRedundantAudioFirst(remote)
        )
    }

    /// Whether `description` lists redundant audio (RED) ahead of Opus: the side it's from takes RED. A side at a tier
    /// that sends none lists Opus first.
    public static func listsRedundantAudioFirst(_ description: SessionDescription) -> Bool {
        let document = SDPLines(description.sdp)
        guard let audio = document.section("audio") else { return false }
        let red = Set(document.payloadTypes("red", in: audio))
        let opus = Set(document.payloadTypes("opus", in: audio))
        let order = document.listedTypes(at: audio.lowerBound)
        guard let firstRed = order.firstIndex(where: red.contains) else { return false }
        guard let firstOpus = order.firstIndex(where: opus.contains) else { return true }
        return firstRed < firstOpus
    }

    private func tuned(_ description: SessionDescription, features: [String], isRemote: Bool) -> SessionDescription {
        var document = SDPLines(description.sdp)
        let audio = preferences.tier.audio
        let packetTime = Int(audio.packetTime / .milliseconds(1))
        let tierLongest = Int(audio.maximumPacketTime / .milliseconds(1))
        // The other side's own most is a limit too: this side never sends it longer packets than it said it takes.
        let peerLongest = isRemote ? document.section("audio").flatMap { document.attribute("maxptime", in: $0) } : nil
        let longest = min(tierLongest, peerLongest ?? tierLongest)
        let wantedPacketTime = packetTime > Self.defaultPacketTime ? packetTime : nil
        var wanted: [String] = []
        if audio.usesInbandFEC {
            wanted.append("useinbandfec=1")
        }
        if audio.usesDTX {
            wanted.append("usedtx=1")
        }
        wanted += features
        let opusTypes = document.payloadTypes("opus")
        for type in opusTypes {
            let parameters = Self.withParameters(
                document.formatParameters(of: type) ?? [],
                wanted: wanted,
                packetTime: wantedPacketTime,
                longest: longest
            )
            document.setFormatParameters(parameters, of: type)
        }
        if let section = document.section("audio") {
            if let wantedPacketTime {
                document.setAttribute("ptime", in: section) { current in
                    min(max(current ?? wantedPacketTime, wantedPacketTime), longest)
                }
            }
            if let section = document.section("audio") {
                document.setAttribute("maxptime", in: section) { _ in longest }
            }
            if !audio.sendsRedundantAudio, let first = opusTypes.first, let section = document.section("audio") {
                let red = document.payloadTypes("red", in: section)
                var types = document.listedTypes(at: section.lowerBound)
                if !red.isEmpty, types.contains(first) {
                    types.removeAll(where: red.contains)
                    if let index = types.firstIndex(of: first) {
                        types.insert(contentsOf: red, at: index + 1)
                        document.setListedTypes(types, at: section.lowerBound)
                    }
                }
            }
        }
        return SessionDescription(kind: description.kind, sdp: document.text)
    }

    /// `parameters` with each of `wanted` added where its name is missing, never changing one that's set, and
    /// `minptime` raised to `packetTime`, never over `longest`: a packet length must fit between the two, or the
    /// encoder can't start.
    static func withParameters(_ parameters: [String], wanted: [String], packetTime: Int?, longest: Int) -> [String] {
        var pairs = parameters
        for parameter in wanted {
            let name = parameter.prefix { $0 != "=" }.lowercased() + "="
            if !pairs.contains(where: { $0.lowercased().hasPrefix(name) }) {
                pairs.append(parameter)
            }
        }
        let index = pairs.firstIndex { $0.lowercased().hasPrefix("minptime=") }
        let current = index.flatMap { Int(pairs[$0].dropFirst("minptime=".count)) }
        let minimum = min(max(current ?? 0, packetTime ?? 0), longest)
        if let index, let current, minimum != current {
            pairs[index] = "minptime=\(minimum)"
        } else if index == nil, let packetTime {
            pairs.insert("minptime=\(min(packetTime, longest))", at: 0)
        }
        return pairs
    }
}
