/// What an app asked of saved items before the outbox loaded them.
struct RequestsBeforeLoading: Sendable {
    /// Items cancelled one by one.
    var cancelledKeys: Set<Key> = []
    /// Destinations whose items were all cancelled.
    var cancelledDestinations: Set<String> = []
    /// Destinations whose items were asked to be sent again.
    var resentDestinations: Set<String> = []
    /// Items added afresh, not from a saved copy.
    var addedKeys: Set<Key> = []
    /// Items added whose saved copy couldn't be read, such as while the device was locked: the load decides between
    /// the two.
    var unreadKeys: Set<Key> = []

    /// Whether the app cancelled `key`'s item.
    func cancels(_ key: Key) -> Bool {
        cancelledKeys.contains(key) || cancelledDestinations.contains(key.destination)
    }
}
