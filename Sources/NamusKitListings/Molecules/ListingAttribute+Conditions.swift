import Foundation

extension ListingAttribute.Condition {
    /// Whether the condition holds for a listing's attribute values.
    ///
    /// A choice condition holds while the attribute's value is a choice holding any of its options, and a flag
    /// condition while the attribute's value is a flag that's on: a missing value, or one of another kind, makes
    /// neither hold.
    public func holds(for values: [ListingAttribute.Key: AttributeValue]) -> Bool {
        switch self {
        case .chosen(let key, let options):
            guard case .choice(let chosen) = values[key] else { return false }
            return chosen.isDisjoint(with: options) == false
        case .isOn(let key):
            return values[key] == .flag(true)
        case .all(let conditions):
            return conditions.allSatisfy { $0.holds(for: values) }
        case .any(let conditions):
            return conditions.contains { $0.holds(for: values) }
        case .not(let condition):
            return condition.holds(for: values) == false
        }
    }

    /// Whether the condition nests more than `limit` levels deep, counting itself as one: the check a catalogue from
    /// the backend passes before it's taken. It looks no deeper than `limit`.
    func nests(deeperThan limit: Int) -> Bool {
        guard limit > 0 else { return true }
        switch self {
        case .chosen, .isOn:
            return false
        case .all(let conditions), .any(let conditions):
            return conditions.contains { $0.nests(deeperThan: limit - 1) }
        case .not(let condition):
            return condition.nests(deeperThan: limit - 1)
        }
    }

    /// Whether every attribute the condition names is among `keys`: the check a catalogue from the backend passes, so
    /// a condition reads only the attributes before its own. Its caller first checks how deep the condition nests.
    func names(onlyAmong keys: Set<ListingAttribute.Key>) -> Bool {
        switch self {
        case .chosen(let key, _), .isOn(let key):
            return keys.contains(key)
        case .all(let conditions), .any(let conditions):
            return conditions.allSatisfy { $0.names(onlyAmong: keys) }
        case .not(let condition):
            return condition.names(onlyAmong: keys)
        }
    }
}

extension ListingAttribute {
    /// Whether the attribute applies, and so is asked, checked and shown, for a listing's attribute values: while its
    /// condition holds, and always when it has none.
    public func applies(to values: [Key: AttributeValue]) -> Bool {
        condition?.holds(for: values) ?? true
    }

    /// The options offered for a listing's attribute values, in the schema's order: the listed options whose
    /// condition holds. Empty for options loaded from the backend, and for an attribute that isn't a choice.
    public func offeredOptions(given values: [Key: AttributeValue]) -> [Option] {
        guard case .choice(let choice) = kind, case .listed(let options) = choice.options else { return [] }
        return options.filter { $0.condition?.holds(for: values) ?? true }
    }
}
