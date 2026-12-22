import Foundation
import NamusKitListings
import Testing

/// A listing's content checked against its category's schema: each field's problems, in a fixed order, with only the
/// attributes that apply checked.
struct SchemaProblemsTests {
    typealias Bicycle = BicycleSchema

    @Test("Content that keeps every rule has no problems")
    func validContent() {
        #expect(Bicycle.schema.problems(in: Bicycle.valid, today: Bicycle.today).isEmpty)
    }

    @Test(
        "A title is missing when blank, too short when trimmed below the fewest, and too long as written",
        arguments: [
            ("", ListingProblem.Kind.missing),
            (" \n\t ", .missing),
            ("Bike", .tooShort(minimum: 5)),
            ("   Bike   ", .tooShort(minimum: 5)),
            (String(repeating: "a", count: 61), .tooLong(maximum: 60)),
            ("  " + String(repeating: "a", count: 59), .tooLong(maximum: 60))
        ] as [(String, ListingProblem.Kind)]
    )
    func titleProblems(title: String, problem: ListingProblem.Kind) {
        #expect(Bicycle.problems { $0.title = title } == [ListingProblem(.title, problem)])
    }

    @Test("A title fits at either end, counted in characters", arguments: [
        "Bikes", String(repeating: "a", count: 60), String(repeating: "🚲", count: 5)
    ])
    func titleFits(title: String) {
        #expect(Bicycle.problems { $0.title = title }.isEmpty)
    }

    @Test("Details may be empty when the fewest is zero, and are too long past the most")
    func details() {
        #expect(Bicycle.problems { $0.details = "" }.isEmpty)
        #expect(Bicycle.problems { $0.details = String(repeating: "a", count: 501) }
            == [ListingProblem(.details, .tooLong(maximum: 500))])
    }

    @Test(
        "A price is missing, below zero, out of bounds or not applicable under the bicycle's rule",
        arguments: [
            (nil, ListingProblem.Kind.missing),
            (Listing.Pricing(amount: -5, currencyCode: "EUR"), .belowMinimum(0)),
            (Listing.Pricing(amount: 5, currencyCode: "EUR"), .belowMinimum(10)),
            (Listing.Pricing(amount: 25_000, currencyCode: "EUR"), .aboveMaximum(20_000)),
            (Listing.Pricing(amount: 450, upperAmount: 500, currencyCode: "EUR"), .notApplicable),
            (Listing.Pricing(amount: 450, currencyCode: "EUR", period: .month), .notApplicable)
        ] as [(Listing.Pricing?, ListingProblem.Kind)]
    )
    func priceProblems(pricing: Listing.Pricing?, problem: ListingProblem.Kind) {
        #expect(Bicycle.problems { $0.pricing = pricing } == [ListingProblem(.price, problem)])
    }

    @Test("A price that's open to offers is not applicable where the rule doesn't allow it")
    func negotiable() {
        var schema = Bicycle.schema
        schema.price?.allowsNegotiable = false
        #expect(schema.problems(in: Bicycle.valid, today: Bicycle.today) == [ListingProblem(.price, .notApplicable)])
    }

    @Test("A price is not applicable without a rule for one, and may be left out where it isn't required")
    func noPriceRule() {
        var schema = Bicycle.schema
        schema.price = nil
        #expect(schema.problems(in: Bicycle.valid, today: Bicycle.today) == [ListingProblem(.price, .notApplicable)])
        var withoutPrice = Bicycle.valid
        withoutPrice.pricing = nil
        #expect(schema.problems(in: withoutPrice, today: Bicycle.today).isEmpty)
        schema.price = .init(isRequired: false)
        #expect(schema.problems(in: withoutPrice, today: Bicycle.today).isEmpty)
    }

    @Test("A range's upper amount is below its lowest under the amount, and out of bounds past the most")
    func ranges() {
        var schema = Bicycle.schema
        schema.price?.allowsRange = true
        func problems(amount: Decimal, upperAmount: Decimal) -> [ListingProblem] {
            var content = Bicycle.valid
            content.pricing = Listing.Pricing(amount: amount, upperAmount: upperAmount, currencyCode: "EUR")
            return schema.problems(in: content, today: Bicycle.today)
        }
        #expect(problems(amount: 450, upperAmount: 600).isEmpty)
        #expect(problems(amount: 450, upperAmount: 450).isEmpty)
        #expect(problems(amount: 450, upperAmount: 400) == [ListingProblem(.price, .belowMinimum(450))])
        #expect(problems(amount: 450, upperAmount: 25_000) == [ListingProblem(.price, .aboveMaximum(20_000))])
    }

    @Test("A price per period needs a period, and one the rule lists")
    func periods() {
        var schema = Bicycle.schema
        schema.price?.periods = [.week, .month]
        func problems(period: Listing.Pricing.Period?) -> [ListingProblem] {
            var content = Bicycle.valid
            content.pricing?.period = period
            return schema.problems(in: content, today: Bicycle.today)
        }
        #expect(problems(period: .month).isEmpty)
        #expect(problems(period: nil) == [ListingProblem(.price, .missing)])
        #expect(problems(period: .year) == [ListingProblem(.price, .notAnOption)])
    }

    @Test("Photos are too few below the fewest and too many past the most")
    func photos() {
        func photos(_ count: Int) -> [Listing.Photo] {
            (0..<count).map { Listing.Photo(id: .sample("photo-\($0)")) }
        }
        #expect(Bicycle.problems { $0.photos = [] } == [ListingProblem(.photos, .tooFewChosen(minimum: 1))])
        #expect(Bicycle.problems { $0.photos = photos(8) }.isEmpty)
        #expect(Bicycle.problems { $0.photos = photos(9) } == [ListingProblem(.photos, .tooManyChosen(maximum: 8))])
    }

    @Test("A locality is missing, where the schema asks for one, when there's none or its name is blank")
    func locality() {
        #expect(Bicycle.problems { $0.locality = nil } == [ListingProblem(.locality, .missing)])
        let blank = Bicycle.problems { $0.locality = Listing.Locality(name: "  ") }
        #expect(blank == [ListingProblem(.locality, .missing)])
        var schema = Bicycle.schema
        schema.requiresLocality = false
        var content = Bicycle.valid
        content.locality = nil
        #expect(schema.problems(in: content, today: Bicycle.today).isEmpty)
    }

    @Test("An attribute that doesn't apply isn't missing, and a value for it isn't checked")
    func onlyWhatApplies() {
        #expect(Bicycle.problems { $0.attributes[Bicycle.range] = .number(12) }.isEmpty)
        let electric: (inout ListingContent) -> Void = { content in
            content.attributes[Bicycle.kind] = .choice(["electric"])
            content.attributes[Bicycle.gears] = .choice(["single"])
        }
        #expect(Bicycle.problems(after: electric) == [ListingProblem(.attribute(Bicycle.range), .missing)])
        let offStep = Bicycle.problems { content in
            electric(&content)
            content.attributes[Bicycle.range] = .number(12)
        }
        #expect(offStep == [ListingProblem(.attribute(Bicycle.range), .notOnStep(5))])
    }

    @Test("An option not offered for the other values is not an option")
    func optionNotOffered() {
        let problems = Bicycle.problems { content in
            content.attributes[Bicycle.kind] = .choice(["electric"])
            content.attributes[Bicycle.range] = .number(60)
        }
        #expect(problems == [ListingProblem(.attribute(Bicycle.gears), .notAnOption)])
    }

    @Test("Problems come title, details, the attributes in the schema's order, price, photos, then locality")
    func order() {
        let problems = Bicycle.problems { content in
            content = ListingContent(
                title: "",
                details: String(repeating: "a", count: 501),
                attributes: [
                    Bicycle.kind: .choice(["road"]), Bicycle.frameSize: .number(39), Bicycle.serial: .text("ab")
                ]
            )
        }
        #expect(problems == [
            ListingProblem(.title, .missing),
            ListingProblem(.details, .tooLong(maximum: 500)),
            ListingProblem(.attribute(Bicycle.frameSize), .belowMinimum(40)),
            ListingProblem(.attribute(Bicycle.serial), .tooShort(minimum: 4)),
            ListingProblem(.price, .missing),
            ListingProblem(.photos, .tooFewChosen(minimum: 1)),
            ListingProblem(.locality, .missing)
        ])
    }
}
