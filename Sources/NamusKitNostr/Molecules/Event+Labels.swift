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
}
