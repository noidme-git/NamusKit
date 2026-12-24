extension UnsignedEvent {
    /// The event's address, when its kind is replaceable or addressable: its kind, its author, and the value of its
    /// first `d` tag, or the empty identifier when it has none or its kind is replaceable (NIP-01). Nil for any other
    /// kind.
    public var address: EventAddress? {
        let identifier = kind.isAddressable ? tags(named: "d").first?.value ?? "" : ""
        return EventAddress(kind: kind, author: author, identifier: identifier)
    }
}

extension Event {
    /// The event's address, when its kind is replaceable or addressable: see ``UnsignedEvent/address``.
    public var address: EventAddress? {
        unsignedEvent.address
    }
}
