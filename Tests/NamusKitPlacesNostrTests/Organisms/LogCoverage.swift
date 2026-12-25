/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "AreaWatchRegistrar": "places-nostr.watches",
        "NostrAreaPostService": "places-nostr.posts"
    ]

    /// The categories of the NamusKitNostr and NamusKitAPI types this kit's types write through with the log they're
    /// given, each under its own category: the transport that sends each post, and the client that sends each watch's
    /// requests, with the middleware that signs them and the guard that follows their redirects.
    static let underlyingCategories: Set<String> = ["nostr.transport", "api", "api.signing", "api.redirects"]

    /// The public types that don't log, and why. The codec seam, the mapping and the signing are pure value code,
    /// which throw what went wrong, or give nil, for the code that calls them to log by counts and codes.
    static let silentTypes: [String: String] = [
        "AreaEventCodec": "A seam: a feed's codec, pure value code that throws what went wrong for its caller to log.",
        "AreaEventMapping": "Pure value code: writes events and filters, and reads posts, throwing or giving nil.",
        "AreaSigning": "A value: which signer signs, passing on what the app's derivation throws for its caller to log."
    ]
}
