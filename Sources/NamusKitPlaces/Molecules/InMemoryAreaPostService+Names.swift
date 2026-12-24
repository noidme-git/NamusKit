extension InMemoryAreaPostService {
    /// The names the service gives its own posts and addresses: `post-1`, `post-2` and so on, and `address-1`,
    /// `address-2` and so on, skipping every name a post it was given or received has, so its own posts never stand
    /// for another's.
    struct Names {
        /// The IDs of the posts it was given or received.
        private var takenIDs: Set<AreaPost<Body>.ID> = []
        /// The addresses of the posts it was given or received.
        private var takenAddresses: Set<AreaPost<Body>.Address> = []
        /// How many post IDs it has tried.
        private var idCount = 0
        /// How many addresses it has tried.
        private var addressCount = 0

        /// Keeps `post`'s ID and address out of the names it makes.
        mutating func take(_ post: AreaPost<Body>) {
            takenIDs.insert(post.id)
            if let address = post.address {
                takenAddresses.insert(address)
            }
        }

        /// A post ID it hasn't made before and no post it was given or received has.
        mutating func nextID() -> AreaPost<Body>.ID {
            Self.next("post", after: &idCount, skipping: takenIDs)
        }

        /// An address it hasn't made before and no post it was given or received has.
        mutating func nextAddress() -> AreaPost<Body>.Address {
            Self.next("address", after: &addressCount, skipping: takenAddresses)
        }

        /// The first name `prefix`-number after `count` that isn't in `taken`, with `count` moved on to its number.
        private static func next<Name: RawRepresentable & Hashable>(
            _ prefix: String,
            after count: inout Int,
            skipping taken: Set<Name>
        ) -> Name where Name.RawValue == String {
            while true {
                count += 1
                let name: Name = identifier("\(prefix)-\(count)")
                if !taken.contains(name) {
                    return name
                }
            }
        }

        /// The identifier of text it makes itself, which is always short enough.
        private static func identifier<Name: RawRepresentable>(_ text: String) -> Name where Name.RawValue == String {
            guard let name = Name(rawValue: text) else {
                preconditionFailure("The service made a name its type refuses: \(text)")
            }
            return name
        }
    }
}
