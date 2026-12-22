import Foundation
import NamusKitListings
import Testing

/// Which attributes apply as values change, what fitting keeps, and what can't change once a listing has been live.
struct SchemaFittingTests {
    typealias Bicycle = BicycleSchema

    @Test("A value left from an attribute that no longer applies doesn't make another apply")
    func staleValues() {
        var content = Bicycle.valid
        content.attributes[Bicycle.chargerIncluded] = .flag(true)
        content.attributes[Bicycle.chargerType] = .choice(["turbo"])
        #expect(Bicycle.schema.applicableAttributes(for: content).map(\.key)
            == [Bicycle.kind, Bicycle.frameSize, Bicycle.gears, Bicycle.colours, Bicycle.model, Bicycle.serial])
        #expect(Bicycle.schema.problems(in: content, today: Bicycle.today).isEmpty)
        content.attributes[Bicycle.kind] = .choice(["electric"])
        content.attributes[Bicycle.range] = .number(60)
        content.attributes[Bicycle.gears] = nil
        #expect(Bicycle.schema.applicableAttributes(for: content).map(\.key) == Bicycle.attributes.map(\.key))
        #expect(Bicycle.schema.problems(in: content, today: Bicycle.today)
            == [ListingProblem(.attribute(Bicycle.chargerType), .notAnOption)])
    }

    @Test("Fitting drops values the schema has no attribute for, values that don't apply, and options not offered")
    func fitted() {
        var content = Bicycle.valid
        content.attributes[.sample("unknown")] = .text("kept nowhere")
        content.attributes[Bicycle.kind] = .choice(["electric"])
        content.attributes[Bicycle.range] = .number(60)
        content.attributes[Bicycle.colours] = .choice(["black", "purple"])
        content.attributes[Bicycle.model] = .choice(["model-from-the-backend"])
        let fitted = Bicycle.schema.fitted(content)
        #expect(fitted.attributes == [
            Bicycle.kind: .choice(["electric"]),
            Bicycle.frameSize: .number(56),
            Bicycle.range: .number(60),
            Bicycle.colours: .choice(["black"]),
            Bicycle.model: .choice(["model-from-the-backend"]),
            Bicycle.serial: .text("WX1234")
        ])
        var withoutAttributes = fitted
        withoutAttributes.attributes = content.attributes
        #expect(withoutAttributes == content)
        #expect(Bicycle.schema.fitted(fitted) == fitted)
    }

    @Test("Fitting drops a chain of values whose first no longer applies, and keeps content that fits as it is")
    func fittedChain() {
        var road = Bicycle.valid
        road.attributes[Bicycle.chargerIncluded] = .flag(true)
        road.attributes[Bicycle.chargerType] = .choice(["fast"])
        #expect(Bicycle.schema.fitted(road) == Bicycle.valid)
        #expect(Bicycle.schema.fitted(Bicycle.valid) == Bicycle.valid)
    }

    @Test("Changing an attribute fixed once live is a problem, in the schema's order; changing another isn't")
    func fixedOnceLive() {
        func fixed(_ keys: ListingAttribute.Key...) -> [ListingProblem] {
            keys.map { ListingProblem(.attribute($0), .fixed) }
        }
        var changed = Bicycle.valid
        changed.attributes[Bicycle.frameSize] = .number(58)
        changed.title = "Road bicycle, 58 cm frame"
        #expect(Bicycle.schema.problems(changing: Bicycle.valid, to: changed).isEmpty)
        changed.attributes[Bicycle.serial] = .text("WX9999")
        #expect(Bicycle.schema.problems(changing: Bicycle.valid, to: changed) == fixed(Bicycle.serial))
        changed.attributes[Bicycle.kind] = .choice(["mountain"])
        #expect(Bicycle.schema.problems(changing: Bicycle.valid, to: changed) == fixed(Bicycle.kind, Bicycle.serial))
        var removed = Bicycle.valid
        removed.attributes[Bicycle.serial] = nil
        #expect(Bicycle.schema.problems(changing: Bicycle.valid, to: removed) == fixed(Bicycle.serial))
        #expect(Bicycle.schema.problems(changing: removed, to: Bicycle.valid) == fixed(Bicycle.serial))
    }
}
