extension InMemoryAreaPostService {
    // swiftlint:disable identifier_name - a read in a cover, as the service's own calls name it
    /// A call the service was asked, with what it named.
    ///
    /// A read records its cover and query, and a write its draft or targets and its key, as they came, so a test can
    /// check what was asked; the service is a stand-in for tests and previews, and never logs.
    public enum Request: Sendable, Hashable {
        /// ``InMemoryAreaPostService/updates(in:matching:)`` of a cover, with a query.
        case updates(in: AreaCover, matching: AreaPostQuery)
        /// ``InMemoryAreaPostService/page(in:matching:after:)`` of a cover, with a query, after a cursor or from the
        /// newest.
        case page(in: AreaCover, matching: AreaPostQuery, after: AreaPost<Body>.Page.Cursor?)
        /// ``InMemoryAreaPostService/posts(_:)`` of targets.
        case posts(Set<AreaPost<Body>.Target>)
        /// ``InMemoryAreaPostService/publish(_:key:)`` of a draft, under its write key.
        case publish(AreaPost<Body>.Draft, key: AreaPost<Body>.WriteKey)
        /// ``InMemoryAreaPostService/withdraw(_:key:)`` of targets, under its write key.
        case withdraw(Set<AreaPost<Body>.Target>, key: AreaPost<Body>.WriteKey)

        /// The kind of call, without what it named.
        public var kind: Kind {
            switch self {
            case .updates: .updates
            case .page: .page
            case .posts: .posts
            case .publish: .publish
            case .withdraw: .withdraw
            }
        }
    }
    // swiftlint:enable identifier_name
}

extension InMemoryAreaPostService.Request {
    /// A kind of call, one for each of ``AreaPostService``'s requirements.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// ``InMemoryAreaPostService/updates(in:matching:)``.
        case updates
        /// ``InMemoryAreaPostService/page(in:matching:after:)``.
        case page
        /// ``InMemoryAreaPostService/posts(_:)``.
        case posts
        /// ``InMemoryAreaPostService/publish(_:key:)``.
        case publish
        /// ``InMemoryAreaPostService/withdraw(_:key:)``.
        case withdraw
    }
}
