import Foundation

/// What a peer connection reports as it happens.
public enum PeerConnectionEvent: Sendable, Hashable {
    /// A local candidate was gathered.
    case candidateGathered(ICECandidate)
    /// Gathering started, or completed.
    case gatheringStateChanged(GatheringState)
    /// The connection's state changed.
    case connectionStateChanged(ConnectionState)
    /// ICE selected a pair to carry the media: the first, or a new one as the connection moves.
    case pairSelected(CandidatePair)
    /// A data channel opened or closed.
    case dataChannelChanged(label: String, isOpen: Bool)
    /// A message came on a data channel.
    case dataReceived(Data, label: String)
}
