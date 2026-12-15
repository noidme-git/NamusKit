/// Where an endpoint's data comes from (spec 8.8.5): the property among `backend`, `provider`, `socket` and
/// `bundled` that it gives.
enum EndpointKind: String, CaseIterable, Hashable, Sendable {
    /// A backend of the manifest, over HTTP.
    case backend
    /// A data provider of the vocabulary.
    case provider
    /// A socket of a backend of the manifest.
    case socket
    /// A content file of the project.
    case bundled
}
