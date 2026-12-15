extension CanonicalFormatTests {
    /// The blocks of 6.6 that print on their header's line: an inline block, and an inline call block.
    static let blockCases: [Case] = [
        Case(
            description: "6.6: an inline block that doesn't fit goes on lines of its own",
            written: """
                screen A() {
                  Button("Add") {
                    on tap { addToCart(productIdentifier: productID, quantity: quantity, giftWrap: true, note: note) }
                  }
                }

                """,
            canonical: """
                screen A() {
                  Button("Add") {
                    on tap {
                      addToCart(productIdentifier: productID, quantity: quantity, giftWrap: true, note: note)
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.6: a call whose block holds one `on` handler with an inline block stays on the call's "
                + "line when the line fits in 100, and its modifiers go one level deeper",
            written: """
                screen A() {
                  VStack {
                    Button("Add") {
                      on tap { add() }
                    }
                    .padding(.small)
                    Button("Add the selected item to the shopping list for this weekend trip.") {
                      on tap { add() }
                    }
                    Button("Add the selected items to the shopping list for this weekend trip.") { on tap { add() } }
                  }
                }

                """,
            canonical: """
                screen A() {
                  VStack {
                    Button("Add") { on tap { add() } }
                      .padding(.small)
                    Button("Add the selected item to the shopping list for this weekend trip.") { on tap { add() } }
                    Button("Add the selected items to the shopping list for this weekend trip.") {
                      on tap { add() }
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.6: a call block with a comment, a handler with an empty block or a second item keeps its "
                + "lines",
            written: """
                screen A() {
                  VStack {
                    Card { on tap { open() } // opens the card
                    }
                    Card {
                      // opens the card
                      on tap { open() }
                    }
                    Button("Later") { on tap {} }
                    Card { on tap { open() }
                      Text("a") }
                  }
                }

                """,
            canonical: """
                screen A() {
                  VStack {
                    Card {
                      on tap { open() } // opens the card
                    }
                    Card {
                      // opens the card
                      on tap { open() }
                    }
                    Button("Later") {
                      on tap {}
                    }
                    Card {
                      Text("a")
                      on tap { open() }
                    }
                  }
                }

                """
        )
    ]
}
