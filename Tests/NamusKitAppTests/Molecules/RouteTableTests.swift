import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The route table turns the app's own links into typed routes, and refuses everything else as the untrusted input it
/// is, saying why without repeating it.
struct RouteTableTests {
    static let origins = LinkOrigins(schemes: ["shop"], hosts: ["shop.example"])

    static let patterns = [
        RoutePattern("home", path: ""),
        RoutePattern("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)]),
        RoutePattern("new-product", path: "products/new"),
        RoutePattern("order", path: "orders/{number}", parameters: [
            "number": .integer(in: 1...), "receipt": .boolean.optional
        ]),
        RoutePattern("search", path: "search", parameters: [
            "q": .text(maximumLength: 100), "page": .integer(in: 1...50).optional
        ]),
        RoutePattern(
            "tag",
            path: "tags/{slug}",
            parameters: ["slug": .token(maximumLength: 20)],
            scene: SceneRole("browse")
        )
    ]

    func table(log: Log = .disabled) throws -> RouteTable {
        var table = RouteTable(origins: Self.origins, log: log)
        for pattern in Self.patterns {
            try table.add(pattern)
        }
        return table
    }

    func route(_ link: String) throws -> Route {
        try table().route(for: try #require(URL(string: link)))
    }

    func refusal(_ link: String) throws -> AppError? {
        let url = try #require(URL(string: link), "\(link)")
        do {
            _ = try table().route(for: url)
            return nil
        } catch let error as AppError {
            return error
        }
    }

    // MARK: Matching

    @Test("Custom-scheme and universal links lead to the same route, with typed parameters")
    func origins() throws {
        let links = [
            "shop://products/42", "shop:products/42", "shop:///products/42", "https://shop.example/products/42",
            "SHOP://products/42", "https://SHOP.example/Products/42", "shop://products/42/", "shop://products/42#top"
        ]
        for link in links {
            let route = try route(link)
            #expect(route.name == "product", "\(link)")
            #expect(route.integer("id") == 42, "\(link)")
            #expect(route.source == .url)
            #expect(route.scene == .main)
        }
    }

    @Test("The root leads to the route with an empty path")
    func root() throws {
        for link in ["shop://", "shop:", "https://shop.example", "https://shop.example/"] {
            #expect(try route(link).name == "home", "\(link)")
        }
    }

    @Test("A literal segment wins over a parameter, whatever order the routes were added in")
    func specificity() throws {
        #expect(try route("shop://products/new").name == "new-product")
        #expect(try table().patterns.firstIndex { $0.name == "new-product" }!
            < table().patterns.firstIndex { $0.name == "product" }!)
    }

    @Test("A literal has one spelling but for its ASCII case: a letter Unicode lowers to ASCII doesn't match")
    func literalSpelling() throws {
        var table = RouteTable(origins: Self.origins)
        try table.add(RoutePattern("bookmarks", path: "bookmarks"))
        #expect(try table.route(for: try #require(URL(string: "shop://BookMarks"))).name == "bookmarks")
        // KELVIN SIGN, U+212A, which Unicode lowers to "k".
        let kelvin = try #require(URL(string: "shop://boo%E2%84%AAmarks"))
        #expect(throws: AppError.unknownRoute) { try table.route(for: kelvin) }
        #expect(throws: AppError.unknownRoute) { try table.route(forPath: "BOO\u{212A}MARKS", from: .notification) }
    }

    @Test("A query is read as a URL's: a plus sign stays a plus sign, and %20 is a space")
    func plusIsLiteral() throws {
        #expect(try route("shop://search?q=red+shoes").text("q") == "red+shoes")
        #expect(try route("https://shop.example/search?q=red%20shoes").text("q") == "red shoes")
    }

    @Test("Query parameters are read by their rules; optional ones may be left out, others ignored")
    func query() throws {
        let order = try route("shop://orders/7?receipt=true&utm_source=mail")
        #expect(order.parameters == ["number": .integer(7), "receipt": .boolean(true)])
        #expect(try route("shop://orders/7").parameters == ["number": .integer(7)])
        let search = try route("shop://search?q=caf%C3%A9&page=2")
        #expect(search.text("q") == "café")
        #expect(search.integer("page") == 2)
        #expect(try route("shop://search?q=a+b").text("q") == "a+b")
    }

    @Test("Parameters keep their case; the route carries its scene")
    func caseAndScene() throws {
        let tag = try route("shop://tags/Blue_Cap")
        #expect(tag.text("slug") == "Blue_Cap")
        #expect(tag.scene == SceneRole("browse"))
    }

    @Test("A path from a notification is read the same way, its query as plain text")
    func paths() throws {
        let table = try table()
        let order = try table.route(forPath: "/orders/7", query: ["receipt": "1"], from: .notification)
        #expect(order.name == "order")
        #expect(order.boolean("receipt") == true)
        #expect(order.source == .notification)
        #expect(try table.route(forPath: "search", query: ["q": "caf%C3%A9"], from: .shortcut).text("q") == "caf%C3%A9")
        #expect(throws: AppError.malformedLink) { try table.route(forPath: "products/4%ZZ", from: .notification) }
        #expect(throws: AppError.malformedLink) {
            try table.route(forPath: "search", query: ["q\u{0}": "x"], from: .notification)
        }
        #expect(throws: AppError.linkTooLong) {
            try table.route(forPath: "search", query: ["q": String(repeating: "a", count: 2_100)], from: .notification)
        }
    }

    // MARK: Refusing

    @Test("Links from other schemes and hosts, or over plain HTTP, are refused")
    func unaccepted() throws {
        for link in ["other://products/1", "http://shop.example/products/1", "https://evil.example/products/1",
                     "https://shop.example.evil/products/1", "https://sub.shop.example/products/1",
                     "mailto:a@shop.example",
                     "file:///products/1"] {
            #expect(try refusal(link) == .unacceptedLink, "\(link)")
        }
    }

    @Test("Links with a user, password or port, or a bad path or query, are malformed")
    func malformed() throws {
        let links = [
            "https://user@shop.example/products/1", "https://user:secret@shop.example/products/1",
            "https://shop.example:8443/products/1", "shop://products//42", "shop://products/%2F42",
            "shop://products/..", "shop://products/%2E%2E", "shop://products/.", "shop://search?q=a&q=b",
            "shop://search?q=a%00b", "shop://search?q=a%E2%80%AEb", "shop://search?q=a%0Ab", "shop://search?=x&q=a",
            "shop://tags/a%E2%80%8Bb",
            "shop://" + Array(repeating: "a", count: 17).joined(separator: "/"),
            "shop://search?q=a&" + (1...32).map { "k\($0)=v" }.joined(separator: "&")
        ]
        for link in links {
            #expect(try refusal(link) == .malformedLink, "\(link)")
        }
    }

    @Test("A link longer than the table reads is refused before it's read")
    func tooLong() throws {
        #expect(try refusal("shop://search?q=" + String(repeating: "a", count: 2_048)) == .linkTooLong)
    }

    @Test("A well-formed link no route matches is unknown")
    func unknown() throws {
        let links = [
            "shop://nothing/here", "shop://products", "shop://products/1/reviews", "https://shop.example/orders"
        ]
        for link in links {
            #expect(try refusal(link) == .unknownRoute, "\(link)")
        }
    }

    @Test("A parameter its route's rules refuse, or a required one left out, names the route and parameter")
    func parameters() throws {
        #expect(try refusal("shop://products/0") == .invalidParameter(route: "product", parameter: "id"))
        #expect(try refusal("shop://products/abc") == .invalidParameter(route: "product", parameter: "id"))
        #expect(try refusal("shop://products/007") == .invalidParameter(route: "product", parameter: "id"))
        #expect(try refusal("shop://search?q=x&page=99") == .invalidParameter(route: "search", parameter: "page"))
        #expect(try refusal("shop://search?q=") == .invalidParameter(route: "search", parameter: "q"))
        #expect(try refusal("shop://search?q") == .invalidParameter(route: "search", parameter: "q"))
        #expect(try refusal("shop://search") == .missingParameter(route: "search", parameter: "q"))
        #expect(try refusal("shop://tags/a.b") == .invalidParameter(route: "tag", parameter: "slug"))
        #expect(try refusal("shop://orders/1?receipt=yes") == .invalidParameter(route: "order", parameter: "receipt"))
    }

    @Test("Without origins, every URL is refused and only paths are read")
    func noOrigins() throws {
        var table = RouteTable()
        try table.add(RoutePattern("home", path: ""))
        #expect(throws: AppError.unacceptedLink) { try table.route(for: URL(string: "https://example.com/")!) }
        #expect(try table.route(forPath: "", from: .app).name == "home")
    }

    // MARK: Patterns

    @Test("Patterns a table can't use are refused when they're added")
    func invalidPatterns() {
        let invalid: [RoutePattern] = [
            RoutePattern("", path: "x"),
            RoutePattern("a", path: "products/{id}"),
            RoutePattern("a", path: "products/{id}", parameters: ["id": .integer().optional]),
            RoutePattern("a", path: "products//x"),
            RoutePattern("a", path: "products/a b"),
            RoutePattern("a", path: "../x"),
            RoutePattern("a", path: "products/{id}/{id}", parameters: ["id": .integer()]),
            RoutePattern("a", path: "products/{}"),
            RoutePattern("a", path: "products/{bad name}", parameters: ["bad name": .integer()]),
            RoutePattern("a", path: "search", parameters: ["bad name": .text()]),
            RoutePattern("a", path: "café"),
            RoutePattern("a", path: Array(repeating: "a", count: 17).joined(separator: "/"))
        ]
        for pattern in invalid {
            var table = RouteTable()
            #expect(throws: AppError.invalidRoute(pattern.name), "\(pattern.path)") { try table.add(pattern) }
            #expect(table.patterns.isEmpty)
        }
    }

    @Test("A second route with a name or a shape already taken is refused")
    func duplicates() throws {
        var table = RouteTable()
        try table.add(RoutePattern("product", path: "products/{id}", parameters: ["id": .integer()]))
        #expect(throws: AppError.duplicateRoute("product")) { try table.add(RoutePattern("product", path: "other")) }
        #expect(throws: AppError.duplicateRoute("slug")) {
            try table.add(RoutePattern("slug", path: "Products/{slug}", parameters: ["slug": .token()]))
        }
        try table.add(RoutePattern("products", path: "products"))
        #expect(table.patterns.map(\.name) == ["products", "product"])
    }

    // MARK: Log

    @Test("The table logs routes added and matched at debug, refusals at warning, never a link's text")
    func log() throws {
        let sink = InMemoryLogSink()
        let table = try table(log: testLog(sink))
        _ = try table.route(for: URL(string: "shop://search?q=zebra")!)
        _ = try? table.route(for: URL(string: "shop://products/zebra")!)
        _ = try? table.route(for: URL(string: "https://zebra.example/products/1")!)
        _ = try? table.route(forPath: "zebra/zebra", from: .notification)
        var invalid = table
        _ = try? invalid.add(RoutePattern("broken", path: "zebra/{id}"))
        let entries = sink.entries
        #expect(entries.allSatisfy { $0.category == "app.routes" })
        #expect(entries.filter { $0.level == .debug }.count == Self.patterns.count + 1)
        #expect(entries.contains { $0.level == .debug && $0.message == "matched the route search from url" })
        #expect(entries.contains {
            $0.level == .warning && $0.message == "refused a link from url: AppError.invalidParameter product.id"
        })
        #expect(entries.contains {
            $0.level == .warning && $0.message == "refused a link from url: AppError.unacceptedLink"
        })
        #expect(entries.contains {
            $0.level == .warning && $0.message == "refused a link from notification: AppError.unknownRoute"
        })
        #expect(entries.contains {
            $0.level == .error && $0.message == "refused the route broken: AppError.invalidRoute broken"
        })
        #expect(entries.allSatisfy { !$0.message.contains("zebra") })
    }
}
