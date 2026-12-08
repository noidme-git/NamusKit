import Testing
@testable import NamusKitAI

@Suite struct PromptTemplateTests {
    /// Placeholders are listed once each, in the order they first appear; spaces just inside the braces are allowed.
    @Test func placeholdersAreListedOnceInOrder() throws {
        let template = try PromptTemplate("Reply to {{ sender }} about {{topic}}. Sign off to {{sender}}.")
        #expect(template.placeholders == ["sender", "topic"])
        #expect(template.text == "Reply to {{ sender }} about {{topic}}. Sign off to {{sender}}.")
    }

    /// Every placeholder is replaced by its value, each time it appears.
    @Test func everyPlaceholderTakesItsValue() throws {
        let template = try PromptTemplate("Reply to {{ sender }} about {{topic}}. Sign off to {{sender}}.")
        let prompt = try template.filled(with: ["sender": "Asha", "topic": "the picnic"])
        #expect(prompt == "Reply to Asha about the picnic. Sign off to Asha.")
    }

    /// A template with no placeholders is its own prompt.
    @Test func aTemplateWithoutPlaceholdersIsItsOwnPrompt() throws {
        let template = try PromptTemplate("Write a haiku about rain.")
        #expect(template.placeholders.isEmpty)
        #expect(try template.filled(with: [:]) == "Write a haiku about rain.")
    }

    /// Names start with a letter or an underscore and go on with letters, digits and underscores.
    @Test(arguments: ["{{note}}", "{{_draft}}", "{{note2}}", "{{first_name}}", "{{Note}}", "{{\tnote\t}}"])
    func validNamesAreAccepted(_ text: String) throws {
        #expect(try PromptTemplate(text).placeholders.count == 1)
    }

    /// A placeholder that isn't closed, or whose name isn't valid, makes the template invalid.
    @Test(arguments: [
        "{{", "Hi {{name", "Hi {{name}", "{{}}", "{{ }}", "{{first name}}", "{{2nd}}", "{{na-me}}", "{{{name}}}",
        "{{name {{other}}", "{{naïve}}"
    ])
    func malformedPlaceholdersAreRejected(_ text: String) {
        #expect(throws: AIError.invalidTemplate) {
            try PromptTemplate(text)
        }
    }

    /// Single braces, and closing braces with no opening ones, are prompt text.
    @Test func singleBracesArePromptText() throws {
        let template = try PromptTemplate(#"Answer as JSON like {"name": "x"} for {{person}}. }} stays."#)
        #expect(template.placeholders == ["person"])
        let prompt = try template.filled(with: ["person": "Ravi"])
        #expect(prompt == #"Answer as JSON like {"name": "x"} for Ravi. }} stays."#)
    }

    /// A value limit has to be positive.
    @Test(arguments: [0, -1])
    func aValueLimitMustBePositive(_ limit: Int) {
        #expect(throws: AIError.invalidTemplate) {
            try PromptTemplate("{{note}}", maximumValueLength: limit)
        }
    }

    /// A placeholder with no value fails, naming the first one missing.
    @Test func aMissingValueFails() throws {
        let template = try PromptTemplate("From {{sender}}: {{message}}")
        #expect(throws: AIError.missingValue(placeholder: "message")) {
            try template.filled(with: ["sender": "Asha"])
        }
        #expect(throws: AIError.missingValue(placeholder: "sender")) {
            try template.filled(with: [:])
        }
    }

    /// A value with no placeholder fails, so a misspelt name never goes unnoticed.
    @Test func aValueWithoutAPlaceholderFails() throws {
        let template = try PromptTemplate("Summarise: {{message}}")
        #expect(throws: AIError.unexpectedValue(placeholder: "mesage")) {
            try template.filled(with: ["message": "Hi", "mesage": "Hi"])
        }
        #expect(throws: AIError.unexpectedValue(placeholder: "extra")) {
            try PromptTemplate("No placeholders.").filled(with: ["extra": "x"])
        }
    }

    /// Values go in as given, in one pass: placeholders written inside a value stay as text.
    @Test func valuesAreNeverReadAsTemplateText() throws {
        let template = try PromptTemplate("Message: {{message}}\nSender: {{sender}}")
        let prompt = try template.filled(with: ["message": "Say {{sender}} and {{nothing}}", "sender": "Asha"])
        #expect(prompt == "Message: Say {{sender}} and {{nothing}}\nSender: Asha")
    }

    /// Control characters are removed from values; tabs and newlines stay, and every line break becomes a newline.
    @Test func controlCharactersAreRemovedFromValues() throws {
        let template = try PromptTemplate("<{{value}}>")
        let cases: [(value: String, expected: String)] = [
            ("a\u{0}b\u{7}c", "abc"),
            ("\u{1B}[31mred", "[31mred"),
            ("a\tb\nc", "a\tb\nc"),
            ("one\r\ntwo\rthree", "one\ntwo\nthree"),
            ("\r\r\n", "\n\n"),
            ("a\u{85}b\u{2028}c\u{2029}d", "a\nb\nc\nd"),
            ("café 👨‍👩‍👧 नमस्ते", "café 👨‍👩‍👧 नमस्ते")
        ]
        for (value, expected) in cases {
            #expect(try template.filled(with: ["value": value]) == "<\(expected)>", "\(value.debugDescription)")
        }
    }

    /// The template's own text is never changed, control characters and all.
    @Test func theTemplatesOwnTextStaysAsWritten() throws {
        let template = try PromptTemplate("Line one\r\nTab\there: {{value}}")
        #expect(try template.filled(with: ["value": "x"]) == "Line one\r\nTab\there: x")
    }

    /// With a limit, a longer value is cut to that many characters, never inside one; shorter values are whole.
    @Test func longValuesAreCutToTheLimit() throws {
        let template = try PromptTemplate("[{{a}}|{{b}}]", maximumValueLength: 3)
        #expect(template.maximumValueLength == 3)
        let prompt = try template.filled(with: ["a": "ab👨‍👩‍👧cd", "b": "xy"])
        #expect(prompt == "[ab👨‍👩‍👧|xy]")
    }

    /// The limit counts what's left once control characters are gone.
    @Test func theLimitCountsTheCleanedValue() throws {
        let template = try PromptTemplate("{{a}}", maximumValueLength: 3)
        #expect(try template.filled(with: ["a": "\u{0}\u{0}abcd"]) == "abc")
    }

    /// Templates that read the same are equal.
    @Test func templatesThatReadTheSameAreEqual() throws {
        #expect(try PromptTemplate("Hi {{name}}") == PromptTemplate("Hi {{name}}"))
        #expect(try PromptTemplate("Hi {{name}}") != PromptTemplate("Hi {{name}}", maximumValueLength: 10))
    }
}
