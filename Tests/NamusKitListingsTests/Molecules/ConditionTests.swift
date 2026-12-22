import Foundation
import NamusKitListings
import Testing

/// When an attribute is asked and an option offered: conditions on the values of other attributes.
struct ConditionTests {
    typealias Condition = ListingAttribute.Condition

    /// A bicycle's kind, a choice.
    static let kind = ListingAttribute.Key.sample("kind")
    /// Whether an electric bicycle comes with its charger, a flag.
    static let chargerIncluded = ListingAttribute.Key.sample("charger-included")

    /// An electric bicycle's values, with its charger included.
    static let electric: [ListingAttribute.Key: AttributeValue] = [
        kind: .choice(["electric"]), chargerIncluded: .flag(true)
    ]

    @Test("A choice condition holds while any of its options is chosen, and never for another kind of value")
    func chosen() {
        #expect(Condition.chosen(Self.kind, anyOf: ["electric", "cargo"]).holds(for: Self.electric))
        #expect(Condition.chosen(Self.kind, anyOf: ["road"]).holds(for: Self.electric) == false)
        #expect(Condition.chosen(Self.kind, anyOf: []).holds(for: Self.electric) == false)
        #expect(Condition.chosen(Self.kind, anyOf: ["electric"]).holds(for: [:]) == false)
        #expect(Condition.chosen(Self.kind, anyOf: ["electric"]).holds(for: [Self.kind: .text("electric")]) == false)
    }

    @Test("A flag condition holds only while the flag is on")
    func isOn() {
        #expect(Condition.isOn(Self.chargerIncluded).holds(for: Self.electric))
        #expect(Condition.isOn(Self.chargerIncluded).holds(for: [Self.chargerIncluded: .flag(false)]) == false)
        #expect(Condition.isOn(Self.chargerIncluded).holds(for: [:]) == false)
        #expect(Condition.isOn(Self.kind).holds(for: Self.electric) == false)
    }

    @Test("All holds when every condition does, and with none; any when one does, and never with none")
    func allAndAny() {
        let holds = Condition.isOn(Self.chargerIncluded)
        let fails = Condition.chosen(Self.kind, anyOf: ["road"])
        #expect(Condition.all([holds, holds]).holds(for: Self.electric))
        #expect(Condition.all([holds, fails]).holds(for: Self.electric) == false)
        #expect(Condition.all([]).holds(for: Self.electric))
        #expect(Condition.any([fails, holds]).holds(for: Self.electric))
        #expect(Condition.any([fails, fails]).holds(for: Self.electric) == false)
        #expect(Condition.any([]).holds(for: Self.electric) == false)
    }

    @Test("Not holds when its condition doesn't")
    func negation() {
        #expect(Condition.not(.chosen(Self.kind, anyOf: ["road"])).holds(for: Self.electric))
        #expect(Condition.not(.isOn(Self.chargerIncluded)).holds(for: Self.electric) == false)
        #expect(Condition.not(.not(.isOn(Self.chargerIncluded))).holds(for: Self.electric))
    }

    @Test("An attribute applies while its condition holds, and always without one")
    func applies() {
        var range = ListingAttribute(
            key: .sample("range"),
            title: "Range",
            kind: .number(bounds: nil, step: nil, measure: .length(.kilometers)),
            condition: .chosen(Self.kind, anyOf: ["electric"])
        )
        #expect(range.applies(to: Self.electric))
        #expect(range.applies(to: [Self.kind: .choice(["road"])]) == false)
        range.condition = nil
        #expect(range.applies(to: [:]))
    }

    @Test("A listed choice offers the options whose condition holds, in its order; any other attribute offers none")
    func offeredOptions() {
        let gears = ListingAttribute(
            key: .sample("gears"),
            title: "Gears",
            kind: .choice(.init(options: .listed([
                .init(id: "single", title: "Single speed"),
                .init(id: "hub", title: "Hub gears", condition: .not(.chosen(Self.kind, anyOf: ["road"]))),
                .init(id: "derailleur", title: "Derailleur", condition: .chosen(Self.kind, anyOf: ["road", "mountain"]))
            ])))
        )
        #expect(gears.offeredOptions(given: Self.electric).map(\.id) == ["single", "hub"])
        #expect(gears.offeredOptions(given: [Self.kind: .choice(["road"])]).map(\.id) == ["single", "derailleur"])
        let model = ListingAttribute(
            key: .sample("model"), title: "Model", kind: .choice(.init(options: .loaded(dependsOn: [Self.kind])))
        )
        #expect(model.offeredOptions(given: Self.electric).isEmpty)
        let charger = ListingAttribute(key: Self.chargerIncluded, title: "Charger included", kind: .flag)
        #expect(charger.offeredOptions(given: Self.electric).isEmpty)
    }
}
