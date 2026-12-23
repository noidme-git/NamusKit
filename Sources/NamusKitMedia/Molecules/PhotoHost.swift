/// Where public photos are kept: a service that publishes a photo where anyone with its address can fetch it, and
/// takes it down again.
///
/// A host takes only a ``PreparedPhoto``, which an app gets only from ``PhotoProcessor``, so nothing straight from a
/// camera is published; and only one prepared with ``MetadataPolicy/removeAll``, so nothing published says where it
/// was taken or with what. Every host publishes the thumbnail beside the photo when it has one.
///
/// This kit sends nothing itself: the seam is this protocol, and a host that sends photos over a network lives in a
/// wiring kit, which an app passes in where photos are published.
///
/// ```swift
/// let photo = try await PhotoProcessor(log: log).prepare(.file(pickedURL), settings: .standard)
/// let hosted = try await host.publish(photo)
/// ```
public protocol PhotoHost: Sendable {
    /// Publishes `photo`, and its thumbnail when it has one, and says where they're kept.
    ///
    /// - Throws: ``MediaError/metadataNotRemoved`` for a photo that keeps metadata, before any work;
    ///   ``MediaError/hostUnavailable``, ``MediaError/hostRefused``, ``MediaError/rateLimited(retryAfter:)``,
    ///   ``MediaError/unauthorized`` or ``MediaError/tooLarge`` when the host doesn't keep it; and
    ///   ``MediaError/cancelled``.
    func publish(_ photo: PreparedPhoto) async throws(MediaError) -> HostedPhoto

    /// Takes down `photo`, which this host published, and its thumbnail.
    ///
    /// - Throws: ``MediaError/hostUnavailable``, ``MediaError/hostRefused``,
    ///   ``MediaError/rateLimited(retryAfter:)`` or ``MediaError/unauthorized`` when the host doesn't take it down;
    ///   and ``MediaError/cancelled``.
    func remove(_ photo: HostedPhoto) async throws(MediaError)
}
