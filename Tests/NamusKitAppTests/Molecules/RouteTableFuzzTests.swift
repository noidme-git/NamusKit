import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// Random links, made of the pieces that make links tricky, never crash the route table, and whatever it accepts is a
/// known route with values its rules accept.
struct RouteTableFuzzTests {
    /// Pieces that make links tricky: separators, encodings, dots, controls, invisible characters, long runs.
    static let pieces = [
        "products", "orders", "search", "tags", "new", "42", "-1", "0", "007", "9999999999999999999999", "%2F", "%2f",
        "%00", "%0A", "%E2%80%AE", "%E2%80%8B", "..", ".", "", "?", "&", "=", "q", "page", "receipt", "true", "#", "%",
        "%ZZ", "+", " ", "é", "/", "//", "\\", "@", ":", ";", "𝔘", "%F0%9F%98%80", "zebra", "a", "Blue_Cap", "~"
    ]

    @Test("Random links never crash, and what's accepted is a known route with values its rules accept")
    func fuzz() throws {
        let table = try RouteTableTests().table()
        let rules = Dictionary(uniqueKeysWithValues: table.patterns.map { ($0.name, $0.parameters) })
        var random = SeededRandomNumberGenerator(seed: 20_261_209)
        let prefixes = ["shop://", "shop:", "https://shop.example/", "https://shop.example", "http://shop.example/",
                        "SHOP://", "other://", "https://user@shop.example/", ""]
        var accepted = 0
        for _ in 0..<3_000 {
            let count = Int.random(in: 0...8, using: &random)
            let body = (0..<count).map { _ in Self.pieces.randomElement(using: &random)! }.joined()
            let prefix = prefixes.randomElement(using: &random)!
            if let url = URL(string: prefix + body), let route = try? table.route(for: url) {
                accepted += 1
                try expectValid(route, rules: rules)
                #expect(try table.route(for: url) == route, "the same link leads to the same route")
            }
            if let route = try? table.route(forPath: body, from: .notification) {
                try expectValid(route, rules: rules)
            }
        }
        #expect(accepted > 0, "the fuzz reached some routes")
    }

    /// Expects `route` to be a known route, every parameter its own and accepted by its rules as it is.
    func expectValid(_ route: Route, rules: [String: [String: RouteParameter]]) throws {
        let parameters = try #require(rules[route.name], "\(route.name)")
        for (name, value) in route.parameters {
            let rule = try #require(parameters[name], "\(route.name).\(name)")
            let text = switch value {
            case .integer(let number): String(number)
            case .text(let text): text
            case .uuid(let uuid): uuid.uuidString
            case .boolean(let flag): flag ? "true" : "false"
            }
            #expect(rule.value(from: text) == value, "\(route.name).\(name)")
        }
        for (name, rule) in parameters where !rule.isOptional {
            #expect(route.parameters[name] != nil, "\(route.name).\(name)")
        }
    }
}
