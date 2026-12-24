/// Something a page opened over itself, such as a saved list to share, as it was when the person opened it. It opens
/// once for its identity, as a presentation needs, however the value changes while it's open.
struct Opened<Value: Identifiable>: Identifiable, Hashable where Value.ID: Hashable {
    /// What was opened.
    let value: Value

    /// What was opened, as it is now.
    init(_ value: Value) {
        self.value = value
    }

    var id: Value.ID {
        value.id
    }

    static func == (lhs: Opened, rhs: Opened) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
