import Foundation
import Testing
@testable import NamusKitApp

/// Each kind of parameter accepts exactly the values its rules describe, typed, and nothing else.
struct RouteParameterTests {
    @Test("Integers: digits with an optional minus, no leading zeros or plus, within the range")
    func integers() {
        let any = RouteParameter.integer()
        #expect(any.value(from: "42") == .integer(42))
        #expect(any.value(from: "0") == .integer(0))
        #expect(any.value(from: "-7") == .integer(-7))
        #expect(any.value(from: "9223372036854775807") == .integer(Int.max))
        #expect(any.value(from: "-9223372036854775808") == .integer(Int.min))
        for refused in ["", "007", "+7", "-0", "-", "4 2", "4.2", "1e3", "0x10", "٤٢", "9223372036854775808", "42 "] {
            #expect(any.value(from: refused) == nil, "\(refused)")
        }
        let positive = RouteParameter.integer(in: 1...)
        #expect(positive.value(from: "1") == .integer(1))
        #expect(positive.value(from: "0") == nil)
        let small = RouteParameter.integer(in: 1...10)
        #expect(small.value(from: "10") == .integer(10))
        #expect(small.value(from: "11") == nil)
    }

    @Test("Tokens: ASCII letters, digits, hyphens and underscores, within the length")
    func tokens() {
        let token = RouteParameter.token(maximumLength: 8)
        #expect(token.value(from: "blue-cap") == .text("blue-cap"))
        #expect(token.value(from: "A_1") == .text("A_1"))
        for refused in ["", "blue-caps", "blue cap", "café", "a/b", "a.b", "a%20b", "ａ"] {
            #expect(token.value(from: refused) == nil, "\(refused)")
        }
    }

    @Test("Text: any visible characters within the length, never control or invisible formatting ones")
    func text() {
        let text = RouteParameter.text(maximumLength: 5)
        #expect(text.value(from: "café!") == .text("café!"))
        #expect(text.value(from: "नमस्ते") == .text("नमस्ते"), "counted in characters, not bytes")
        #expect(text.value(from: "a b") == .text("a b"))
        for refused in ["", "toolong", "a\nb", "a\u{0}b", "a\u{202E}b", "a\u{200B}b", "a\u{2028}b", "a\u{7F}b"] {
            #expect(text.value(from: refused) == nil, "\(refused.debugDescription)")
        }
    }

    @Test("UUIDs: the usual 36 characters, in either case")
    func uuids() {
        let uuid = UUID()
        #expect(RouteParameter.uuid.value(from: uuid.uuidString) == .uuid(uuid))
        #expect(RouteParameter.uuid.value(from: uuid.uuidString.lowercased()) == .uuid(uuid))
        #expect(RouteParameter.uuid.value(from: String(uuid.uuidString.dropLast())) == nil)
        #expect(RouteParameter.uuid.value(from: "{\(uuid.uuidString)}") == nil)
    }

    @Test("Choices and Booleans: exactly as written")
    func choicesAndBooleans() {
        let colour = RouteParameter.choice(["red", "blue"])
        #expect(colour.value(from: "red") == .text("red"))
        #expect(colour.value(from: "Red") == nil)
        #expect(colour.value(from: "green") == nil)
        #expect(RouteParameter.boolean.value(from: "true") == .boolean(true))
        #expect(RouteParameter.boolean.value(from: "1") == .boolean(true))
        #expect(RouteParameter.boolean.value(from: "false") == .boolean(false))
        #expect(RouteParameter.boolean.value(from: "0") == .boolean(false))
        #expect(RouteParameter.boolean.value(from: "yes") == nil)
        #expect(RouteParameter.boolean.value(from: "TRUE") == nil)
    }

    @Test("Optional keeps the rules and marks the parameter optional")
    func optional() {
        let page = RouteParameter.integer(in: 1...5).optional
        #expect(page.isOptional)
        #expect(RouteParameter.integer(in: 1...5).isOptional == false)
        #expect(page.value(from: "3") == .integer(3))
        #expect(page.value(from: "6") == nil)
    }

    @Test("Lengths below one are raised to one")
    func lengths() {
        #expect(RouteParameter.token(maximumLength: 0).value(from: "a") == .text("a"))
        #expect(RouteParameter.text(maximumLength: -3).value(from: "ab") == nil)
    }
}
