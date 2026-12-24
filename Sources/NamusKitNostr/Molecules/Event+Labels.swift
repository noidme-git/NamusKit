extension UnsignedEvent {
    /// The labels the event carries about itself (NIP-32), read from its `L` and `l` tags by the rules
    /// ``LabelEvent`` gives: such as a listing's labels about its own price.
    public var selfLabels: [LabelEvent.Label] {
        LabelEvent.labels(in: tags)
    }

    /// The event's warning that its content may be sensitive (NIP-36): its first `content-warning` tag; nil when it
    /// has none.
    public var contentWarning: ContentWarningTag? {
        tags(named: "content-warning").first.map { ContentWarningTag(reason: $0.value) }
    }
}

extension Event {
    /// The labels the event carries about itself: see ``UnsignedEvent/selfLabels``.
    public var selfLabels: [LabelEvent.Label] {
        unsignedEvent.selfLabels
    }

    /// The event's content warning: see ``UnsignedEvent/contentWarning``.
    public var contentWarning: ContentWarningTag? {
        unsignedEvent.contentWarning
    }
}

extension Event.Tag {
    /// An `L` tag: the event's labels may be in `namespace` (NIP-32). Every label's namespace needs one, unless the
    /// event declares none at all.
    public static func labelNamespace(_ namespace: String) -> Self {
        Self("L", [namespace])
    }

    /// An `l` tag: the label, marked with its namespace, `["l", value, namespace]` (NIP-32). Declare the namespace
    /// with ``labelNamespace(_:)`` too.
    public static func label(_ label: LabelEvent.Label) -> Self {
        Self("l", [label.value, label.namespace])
    }

    /// A `content-warning` tag: the event's content may be sensitive, for the reason given, if any (NIP-36). An empty
    /// reason is written as none.
    public static func contentWarning(_ reason: String? = nil) -> Self {
        Self("content-warning", reason.flatMap { $0.isEmpty ? nil : [$0] } ?? [])
    }
}
