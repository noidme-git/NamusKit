extension UnsignedEvent {
    /// The value of the event's first `d` tag, which names an addressable event among its author's events of its kind
    /// (NIP-01); nil when it has no `d` tag, or that tag has no value.
    public var identifier: String? {
        tags(named: "d").first?.value
    }

    /// The event's address, when its kind is replaceable or addressable: its kind, its author, and its
    /// ``identifier``, or the empty identifier when it has none or its kind is replaceable (NIP-01). Nil for any other
    /// kind.
    public var address: Event.Address? {
        Event.Address(kind: kind, author: author, identifier: kind.isAddressable ? identifier ?? "" : "")
    }
}

extension Event {
    /// The value of the event's first `d` tag: see ``UnsignedEvent/identifier``.
    public var identifier: String? {
        unsignedEvent.identifier
    }

    /// The event's address, when its kind is replaceable or addressable: see ``UnsignedEvent/address``.
    public var address: Address? {
        unsignedEvent.address
    }
}
