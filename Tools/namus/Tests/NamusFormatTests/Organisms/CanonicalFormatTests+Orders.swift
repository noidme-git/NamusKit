// The cases of ``CanonicalFormatTests`` about the order items print in (6.6, 6.7, 6.10): each a file as written,
// and its canonical form.
extension CanonicalFormatTests {
    static let orderCases: [Case] = [
        Case(
            description: "6.7 group 8: the root view, then `toolbar`, then `bottom`",
            written: """
                screen A() {
                  bottom {
                    Text("b")
                  }
                  toolbar {
                    Text("t")
                  }
                  Text("a")
                }

                """,
            canonical: """
                screen A() {
                  Text("a")

                  toolbar {
                    Text("t")
                  }

                  bottom {
                    Text("b")
                  }
                }

                """
        ),
        Case(
            description: "6.6: modifiers print in the order a runtime applies them, then `fallback` and `id`, then "
                + "any other name in code point order; two with one name keep their order",
            written: """
                screen A() {
                  Text("a").zeta().id(code).fallback(.hidden).a11y(label: "A").padding(.small).alpha()
                    .surface(.card).padding(.large)
                }

                """,
            canonical: """
                screen A() {
                  Text("a")
                    .padding(.small)
                    .padding(.large)
                    .surface(.card)
                    .a11y(label: "A")
                    .fallback(.hidden)
                    .id(code)
                    .alpha()
                    .zeta()
                }

                """
        ),
        Case(
            description: "6.10: imports sort by path, then name; their comments move with them",
            written: """
                import shop "acme/shop" // the shop
                // Formats prices.
                import format "acme/format"
                import cart "acme/shop"

                screen A() {}

                """,
            canonical: """
                // Formats prices.
                import format "acme/format"
                import cart "acme/shop"
                import shop "acme/shop" // the shop

                screen A() {}

                """
        ),
        Case(
            description: "6.6: an example's `given` lines come before its `expect` lines, an alert's properties before "
                + "its buttons",
            written: """
                component Price(price: money plain) {
                  example "cheap" {
                    expect shows "Cheap"
                    given price: money(1.00, "INR")
                  }

                  alert failed {
                    button "OK"
                    title: "Couldn't load"
                  }
                }

                """,
            canonical: """
                component Price(price: money plain) {
                  example "cheap" {
                    given price: money(1.00, "INR")
                    expect shows "Cheap"
                  }

                  alert failed {
                    title: "Couldn't load"
                    button "OK"
                  }
                }

                """
        ),
        Case(
            description: "6.7: a `gen` region's members are ordered by the table, a function's clauses before its "
                + "statements",
            written: """
                component A() {
                  gen @sha256:0000000000000000000000000000000000000000000000000000000000000000 {
                    Text("a")
                    state x: integer plain = 0
                  }
                }

                func f(a: integer) -> integer {
                  return a
                  needs network
                }

                """,
            canonical: """
                component A() {
                  gen @sha256:0000000000000000000000000000000000000000000000000000000000000000 {
                    state x: integer plain = 0

                    Text("a")
                  }
                }

                func f(a: integer) -> integer {
                  needs network
                  return a
                }

                """
        )
    ]
}
