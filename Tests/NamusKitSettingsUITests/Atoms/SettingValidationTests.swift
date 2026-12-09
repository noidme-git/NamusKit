import Foundation
import Testing
@testable import NamusKitSettingsUI

struct SettingValidationTests {
    static let toggle = Setting.toggle("a.toggle", title: "Toggle", default: false)
    static let choice = Setting.choice("a.choice", title: "Choice", options: [
        SettingOption("one", title: "One"), SettingOption("two", title: "Two")
    ], default: "one")
    static let number = Setting.number("a.number", title: "Number", in: 0...1, step: 0.1, default: 0.3)
    static let free = Setting.number("a.free", title: "Free", in: -10...10, default: 0)
    static let text = Setting.text("a.text", title: "Text", default: "hi", maximumLength: 5, allowsEmpty: false)
    static let link = Setting.link("a.link", title: "Link", url: URL(string: "https://example.com")!)
    static let action = Setting.action("a.action", title: "Action") {}
    static let info = Setting.info("a.info", title: "Info", value: "1.0")

    // MARK: Defaults

    @Test("Settings that hold a value have their default as one; links, actions and info have none")
    func defaults() {
        #expect(Self.toggle.defaultValue == .bool(false))
        #expect(Self.choice.defaultValue == .text("one"))
        #expect(Self.number.defaultValue == .number(0.3))
        #expect(Self.text.defaultValue == .text("hi"))
        #expect(Self.link.defaultValue == nil)
        #expect(Self.action.defaultValue == nil)
        #expect(Self.info.defaultValue == nil)
        let holding = [Self.toggle, Self.choice, Self.number, Self.text].map(\.holdsValue)
        let holdingNone = [Self.link, Self.action, Self.info].map(\.holdsValue)
        #expect(holding == [true, true, true, true])
        #expect(holdingNone == [false, false, false])
    }

    @Test("A setting's ID is its key, and the factories keep what they're given")
    func factories() {
        let setting = Setting.toggle(
            "p.x", title: "X", default: true, subtitle: "More", systemImage: "star", keywords: ["k"],
            shownWhen: .isOn("p.y"), isPrivate: true
        )
        #expect(setting.id == "p.x")
        #expect(setting.systemImage == "star")
        #expect(setting.keywords.count == 1)
        #expect(setting.subtitle != nil)
        #expect(setting.shownWhen == .isOn("p.y"))
        #expect(setting.isPrivate)
        #expect(Self.link.isPrivate == false)
        if case .action(let role, _) = Self.action.kind {
            #expect(role == .standard)
        } else {
            Issue.record("Not an action")
        }
    }

    // MARK: Kinds

    @Test("A switch takes only Booleans")
    func toggles() throws {
        #expect(try Self.toggle.validated(true) == true)
        #expect(throws: SettingsError.typeMismatch("a.toggle")) { try Self.toggle.validated(1) }
        #expect(throws: SettingsError.typeMismatch("a.toggle")) { try Self.toggle.validated("true") }
    }

    @Test("A choice takes only its options' IDs")
    func choices() throws {
        #expect(try Self.choice.validated("two") == "two")
        #expect(throws: SettingsError.unknownOption("a.choice")) { try Self.choice.validated("three") }
        #expect(throws: SettingsError.unknownOption("a.choice")) { try Self.choice.validated("One") }
        #expect(throws: SettingsError.typeMismatch("a.choice")) { try Self.choice.validated(true) }
    }

    @Test("A number in range is rounded to its step from the lower bound", arguments: [
        (0.0, 0.0), (0.3, 0.3), (0.34, 0.3), (0.36, 0.4), (0.96, 1.0), (1.0, 1.0)
    ])
    func numbersOnSteps(input: Double, expected: Double) throws {
        #expect(try Self.number.validated(.number(input)) == .number(expected))
    }

    @Test("Rounding to a step never leaves the range, nor lands off a step")
    func stepsStayInRange() throws {
        let setting = Setting.number("a.odd", title: "Odd", in: 0...1, step: 0.3, default: 0)
        #expect(try setting.validated(0.99) == .number(0.9))
        #expect(try setting.validated(1) == .number(0.9))
        let wide = Setting.number("a.wide", title: "Wide", in: 0...1, step: 0.4, default: 0)
        #expect(try wide.validated(1) == .number(0.8))
        let offset = Setting.number("a.offset", title: "Offset", in: 1...2, step: 0.25, default: 1)
        #expect(try offset.validated(1.6) == .number(1.5))
    }

    @Test("Rounding counts from a lower bound with more digits than the step, and lands on a step")
    func lowerBoundDigits() throws {
        let setting = Setting.number("a.fine", title: "Fine", in: 0.123456789...10, step: 1, default: 0.123456789)
        #expect(try setting.validated(1.2) == .number(0.123456789 + 1))
        #expect(try setting.validated(3.9) == .number(0.123456789 + 4))
        let tenths = Setting.number("a.tenths", title: "Tenths", in: 0.1...1, step: 0.1, default: 0.1)
        #expect(try tenths.validated(0.31) == .number(0.3))
    }

    @Test("A large range with a tiny step stays within what a number holds, and in range")
    func largeRangeTinyStep() throws {
        let setting = Setting.number("a.large", title: "Large", in: 0...1_000_000, step: 1e-9, default: 0)
        let value = try #require(try setting.validated(123_456.7891234567).numberValue)
        #expect(abs(value - 123_456.7891234567) < 1e-6)
        #expect((0...1_000_000).contains(value))
    }

    @Test("A number's format is how a screen writes it; a plain number by default")
    func numberFormat() throws {
        let percent = Setting.number("a.percent", title: "Percent", in: 0...1, default: 0.8, format: .percent)
        guard case .number(_, _, _, let format) = percent.kind else {
            Issue.record("Not a number")
            return
        }
        #expect(format.format(0.8).contains("80"))
        #expect(format.format(0.8).contains("%"))
        guard case .number(_, _, _, let plain) = Self.free.kind else {
            Issue.record("Not a number")
            return
        }
        #expect(plain.format(2.5).contains("5"))
        #expect(!plain.format(2.5).contains("%"))
    }

    @Test("A number without a step is kept as it is")
    func freeNumbers() throws {
        #expect(try Self.free.validated(3.14159) == .number(3.14159))
        #expect(try Self.free.validated(-10) == .number(-10))
    }

    @Test("A number outside the range, or not finite, is refused", arguments: [
        -0.01, 1.01, Double.nan, Double.infinity, -Double.infinity
    ])
    func numbersOutOfRange(value: Double) {
        #expect(throws: SettingsError.outOfRange("a.number")) { try Self.number.validated(.number(value)) }
    }

    @Test("A number takes only numbers")
    func numbersAreNumbers() {
        #expect(throws: SettingsError.typeMismatch("a.number")) { try Self.number.validated("0.5") }
    }

    @Test("Text is trimmed to one line", arguments: [
        ("hi", "hi"), ("  hi  ", "hi"), ("a\nb", "a b"), ("\n a \r\n b \n", "a b"), ("a  b", "a  b")
    ])
    func textOnOneLine(input: String, expected: String) throws {
        #expect(try Self.text.validated(.text(input)) == .text(expected))
    }

    @Test("Text longer than allowed, counted in characters after trimming, is refused")
    func textTooLong() throws {
        #expect(try Self.text.validated("  abcde  ") == "abcde")
        #expect(try Self.text.validated("héllo") == "héllo")
        #expect(try Self.text.validated("👩‍👩‍👧‍👦👍") == "👩‍👩‍👧‍👦👍")
        #expect(throws: SettingsError.tooLong("a.text", maximumLength: 5)) { try Self.text.validated("abcdef") }
    }

    @Test("Empty text is refused only where it's needed")
    func emptyText() throws {
        #expect(throws: SettingsError.empty("a.text")) { try Self.text.validated("   \n ") }
        let optional = Setting.text("a.optional", title: "Optional", default: "")
        #expect(try optional.validated("  ") == "")
        #expect(throws: SettingsError.typeMismatch("a.text")) { try Self.text.validated(false) }
    }

    @Test("Links, actions and info hold no value", arguments: [
        SettingValidationTests.link, SettingValidationTests.action, SettingValidationTests.info
    ])
    func noValue(setting: Setting) {
        #expect(throws: SettingsError.holdsNoValue(setting.key)) { try setting.validated(true) }
    }

    // MARK: How settings are made

    @Test("A setting made rightly has no problem")
    func wellMade() {
        let settings = [Self.toggle, Self.choice, Self.number, Self.free, Self.text, Self.link, Self.action, Self.info]
        for setting in settings {
            #expect(setting.definitionProblem == nil, "\(setting.key)")
        }
    }

    @Test("Each way of making a setting wrongly is found")
    func madeWrongly() {
        let cases: [(Setting, Setting.DefinitionProblem)] = [
            (.toggle("", title: "X", default: true), .invalidKey),
            (.toggle("a b", title: "X", default: true), .invalidKey),
            (.toggle("a", title: "X", default: true, shownWhen: .isOn("a")), .conditionOnItself),
            (.choice("a", title: "X", options: [SettingOption("x", title: "X")], default: "y"), .invalidDefault),
            (.choice("a", title: "X", options: [], default: "y"), .invalidDefault),
            (.choice("a", title: "X", options: [
                SettingOption("x", title: "X"), SettingOption("x", title: "Y")
            ], default: "x"), .duplicateOptions),
            (.number("a", title: "X", in: 0...1, default: 2), .invalidDefault),
            (.number("a", title: "X", in: 0...Double.infinity, default: 0), .invalidRange),
            (.number("a", title: "X", in: 0...1, step: 0, default: 0), .invalidStep),
            (.number("a", title: "X", in: 0...1, step: -1, default: 0), .invalidStep),
            (.number("a", title: "X", in: 0...1, step: .nan, default: 0), .invalidStep),
            (.number("a", title: "X", in: 0...1, step: 0.5, default: 0.3), .invalidDefault),
            (.text("a", title: "X", default: "toolong", maximumLength: 3), .invalidDefault),
            (.text("a", title: "X", default: "", allowsEmpty: false), .invalidDefault),
            (.text("a", title: "X", default: " padded ", maximumLength: 10), .invalidDefault),
            (.text("a", title: "X", default: "", maximumLength: -1), .invalidLength)
        ]
        for (setting, problem) in cases {
            #expect(setting.definitionProblem == problem, "\(setting.key): \(problem.rawValue)")
        }
    }
}

struct SettingConditionTests {
    @Test("isOn and isOff hold for the switch's state")
    func switches() {
        #expect(SettingCondition.isOn("a").isMet(by: true))
        #expect(!SettingCondition.isOn("a").isMet(by: false))
        #expect(SettingCondition.isOff("a").isMet(by: false))
        #expect(!SettingCondition.isOff("a").isMet(by: true))
    }

    @Test("equals and differs compare the whole value")
    func values() {
        #expect(SettingCondition.equals("a", "custom").isMet(by: "custom"))
        #expect(!SettingCondition.equals("a", "custom").isMet(by: "auto"))
        #expect(SettingCondition.differs("a", "off").isMet(by: "auto"))
        #expect(!SettingCondition.differs("a", "off").isMet(by: "off"))
        #expect(!SettingCondition.isOn("a").isMet(by: 1))
    }

    @Test("No value never holds, whatever the condition")
    func missing() {
        #expect(!SettingCondition.isOn("a").isMet(by: nil))
        #expect(!SettingCondition.isOff("a").isMet(by: nil))
        #expect(!SettingCondition.differs("a", "x").isMet(by: nil))
    }

    @Test("A condition names the key it reads")
    func key() {
        #expect(SettingCondition.isOn("a.b").key == "a.b")
        #expect(SettingCondition.equals("c", 1).key == "c")
    }
}
