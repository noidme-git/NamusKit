/// What went wrong while sending through a ``Mesh`` or one of its radios.
public enum MeshError: Error, Sendable, Hashable {
    /// The mesh isn't running: call ``Mesh/start()`` first.
    case notRunning

    /// No nearby device is connected, so nothing could go out.
    case notConnected

    /// The peer isn't reachable now: it hasn't announced itself, or its announces stopped arriving.
    case peerUnreachable

    /// The payload is longer than the policy's ``Mesh/Policy/maximumMessageLength``, or an announcement longer than
    /// ``Mesh/maximumAnnouncementLength``.
    case payloadTooLarge(length: Int, maximum: Int)

    /// Every link the message would leave by has a full write queue: the radio can't keep up with what's being sent.
    /// Try again later.
    case congested

    /// The link closed, or was never open, so the radio couldn't send on it.
    case linkClosed

    /// The identity's signing key couldn't sign the packet. Not expected with a valid key.
    case signingFailed
}
