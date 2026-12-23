import Foundation
import NamusKitListings
import Testing

/// An attribute's value checked by its kind's rules: text, numbers, money, choices, flags and days.
struct AttributeProblemsTests {
    @Test("An attribute's value is checked by its kind's rules", arguments: AttributeCase.all)
    func problems(attributeCase: AttributeCase) {
        let key = ListingAttribute.Key.sample("asked")
        let attribute = ListingAttribute(
            key: key, title: "Asked", kind: attributeCase.kind, isRequired: attributeCase.isRequired
        )
        let schema = ListingSchema(price: nil, attributes: [attribute])
        let content = ListingContent(title: "A title", attributes: attributeCase.value.map { [key: $0] } ?? [:])
        #expect(
            schema.problems(in: content, today: BicycleSchema.today)
                == attributeCase.problem.map { [ListingProblem(.attribute(key), $0)] } ?? []
        )
    }
}

/// An attribute of one kind, a value for it, and the problem the value has, if any.
struct AttributeCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let kind: ListingAttribute.Kind
    let value: AttributeValue?
    let isRequired: Bool
    let problem: ListingProblem.Kind?

    /// A case named `testDescription`: an attribute of `kind`, required or not, whose `value` has `problem`.
    init(
        _ testDescription: String,
        _ kind: ListingAttribute.Kind,
        _ value: AttributeValue?,
        isRequired: Bool = false,
        _ problem: ListingProblem.Kind?
    ) {
        self.testDescription = testDescription
        self.kind = kind
        self.value = value
        self.isRequired = isRequired
        self.problem = problem
    }

    /// A choice of the options `a`, `b`, `c` and `d`.
    static func letters(allowsMultiple: Bool = false, chosenCount: ClosedRange<Int>? = nil) -> ListingAttribute.Kind {
        .choice(.init(
            options: BicycleSchema.listed(["a", "b", "c", "d"]),
            allowsMultiple: allowsMultiple,
            chosenCount: chosenCount
        ))
    }

    /// The value for the day `day` of `month` in `year`.
    static func day(_ year: Int, _ month: Int, _ day: Int?) -> AttributeValue {
        .date(DateComponents(year: year, month: month, day: day))
    }

    static let text = ListingAttribute.Kind.text(length: 4...20, isMultiline: false)
    static let size = ListingAttribute.Kind.number(bounds: 40...70, step: 1, measure: .length(.centimeters))
    static let range = ListingAttribute.Kind.number(bounds: 10...300, step: 5, measure: .length(.kilometers))
    static let quarters = ListingAttribute.Kind.number(bounds: nil, step: 0.25, measure: .plain)
    static let anyNumber = ListingAttribute.Kind.number(bounds: nil, step: nil, measure: .plain)
    static let noStep = ListingAttribute.Kind.number(bounds: nil, step: 0, measure: .plain)
    static let deposit = ListingAttribute.Kind.money(bounds: 100...500, period: nil)
    static let monthly = ListingAttribute.Kind.money(bounds: nil, period: .month)
    static let one = letters()
    static let twoOrThree = letters(allowsMultiple: true, chosenCount: 2...3)
    static let anyLetters = letters(allowsMultiple: true)
    static let loaded = ListingAttribute.Kind.choice(.init(options: .loaded(dependsOn: [])))
    static let freeDate = ListingAttribute.Kind.date(daysFromToday: 0...90)
    static let anyDate = ListingAttribute.Kind.date(daysFromToday: nil)

    static let all: [AttributeCase] = [
        AttributeCase("required, without a value", text, nil, isRequired: true, .missing),
        AttributeCase("required, with blank text", text, .text("  "), isRequired: true, .missing),
        AttributeCase("required, with no option", one, .choice([]), isRequired: true, .missing),
        AttributeCase("optional, without a value", text, nil, nil),
        AttributeCase("optional, with blank text", text, .text("  "), nil),
        AttributeCase("optional, with no option", twoOrThree, .choice([]), nil),
        AttributeCase("text too short once trimmed", text, .text(" abc "), .tooShort(minimum: 4)),
        AttributeCase("text too long", text, .text(String(repeating: "a", count: 21)), .tooLong(maximum: 20)),
        AttributeCase("text that fits", text, .text("WX1234"), nil),
        AttributeCase("a number below the lowest", size, .number(39), .belowMinimum(40)),
        AttributeCase("a number past the highest", size, .number(71), .aboveMaximum(70)),
        AttributeCase("a number off its step", size, .number(56.5), .notOnStep(1)),
        AttributeCase("a number at the highest", size, .number(70), nil),
        AttributeCase("a step counted from the lowest", range, .number(12), .notOnStep(5)),
        AttributeCase("a step from the lowest", range, .number(15), nil),
        AttributeCase("a step counted from zero", quarters, .number(1.625), .notOnStep(0.25)),
        AttributeCase("a step from zero, below it", quarters, .number(-1.75), nil),
        AttributeCase("any number", anyNumber, .number(-3.5), nil),
        AttributeCase("a step that isn't positive", noStep, .number(1.5), nil),
        AttributeCase("money below the lowest", deposit, .money(50, currencyCode: "EUR"), .belowMinimum(100)),
        AttributeCase("money past the highest", deposit, .money(501, currencyCode: "EUR"), .aboveMaximum(500)),
        AttributeCase("money within its bounds", deposit, .money(250, currencyCode: "EUR"), nil),
        AttributeCase("money below zero", monthly, .money(-1, currencyCode: "EUR"), .belowMinimum(0)),
        AttributeCase("an option not listed", one, .choice(["e"]), .notAnOption),
        AttributeCase("two options for one choice", one, .choice(["a", "b"]), .tooManyChosen(maximum: 1)),
        AttributeCase("one option", one, .choice(["a"]), nil),
        AttributeCase("too few options", twoOrThree, .choice(["a"]), .tooFewChosen(minimum: 2)),
        AttributeCase("too many options", twoOrThree, .choice(["a", "b", "c", "d"]), .tooManyChosen(maximum: 3)),
        AttributeCase("any number of options", anyLetters, .choice(["a", "b", "c", "d"]), nil),
        AttributeCase("a loaded option", loaded, .choice(["anything"]), nil),
        AttributeCase("two loaded options for one choice", loaded, .choice(["x", "y"]), .tooManyChosen(maximum: 1)),
        AttributeCase("a flag off", .flag, .flag(false), nil),
        AttributeCase("a day too early", freeDate, day(2027, 1, 14), .tooEarly),
        AttributeCase("today", freeDate, day(2027, 1, 15), nil),
        AttributeCase("the last day", freeDate, day(2027, 4, 15), nil),
        AttributeCase("a day too late", freeDate, day(2027, 4, 16), .tooLate),
        AttributeCase("a day that doesn't exist", freeDate, day(2027, 2, 30), .wrongKind),
        AttributeCase("a month without a day", freeDate, day(2027, 2, nil), .wrongKind),
        AttributeCase("any day", anyDate, day(1999, 12, 31), nil),
        AttributeCase("text for a number", size, .text("56"), .wrongKind),
        AttributeCase("a number for text", text, .number(1234), .wrongKind),
        AttributeCase("an option for a flag", .flag, .choice(["yes"]), .wrongKind),
        AttributeCase("a flag for a choice", one, .flag(true), .wrongKind),
        AttributeCase("a number for money", deposit, .number(250), .wrongKind),
        AttributeCase("text for a day", freeDate, .text("tomorrow"), .wrongKind)
    ]
}
