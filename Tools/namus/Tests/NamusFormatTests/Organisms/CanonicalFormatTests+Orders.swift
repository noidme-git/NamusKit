// The cases of ``CanonicalFormatTests`` about the order items print in (6.6, 6.7, 6.10): each a file as written,
// and its canonical form.
extension CanonicalFormatTests {
    static let orderCases: [Case] = [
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
                molecule Price(price: money plain) {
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
                molecule Price(price: money plain) {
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
                molecule A() {
                  gen @sha256:0000000000000000000000000000000000000000000000000000000000000000 {
                    body {
                      Text("a")
                    }
                    state x: integer plain = 0
                  }
                }

                func f(a: integer) -> integer {
                  return a
                  needs network
                }

                """,
            canonical: """
                molecule A() {
                  gen @sha256:0000000000000000000000000000000000000000000000000000000000000000 {
                    state x: integer plain = 0

                    body {
                      Text("a")
                    }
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
