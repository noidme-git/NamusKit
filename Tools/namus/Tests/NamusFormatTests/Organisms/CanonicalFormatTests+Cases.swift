// The cases of ``CanonicalFormatTests``: each a file as written, and its canonical form.
extension CanonicalFormatTests {
    static let cases: [Case] = [
        Case(
            description: "6.5: a declaration that fits stays on its line, at 90 columns",
            written: """
                func discounted(price: money, off: decimal, floor: money, label: string max 40) -> money {
                  return price
                }

                """,
            canonical: """
                func discounted(price: money, off: decimal, floor: money, label: string max 40) -> money {
                  return price
                }

                """
        ),
        Case(
            description: "6.5: a bracket list that doesn't fit breaks, with a comma after each element",
            written: """
                func discounted(price: money, off: decimal, floor: money, label: string max 40, \
                rounding: Rounding) -> money {
                  return price
                }

                """,
            canonical: """
                func discounted(
                  price: money,
                  off: decimal,
                  floor: money,
                  label: string max 40,
                  rounding: Rounding,
                ) -> money {
                  return price
                }

                """
        ),
        Case(
            description: "6.5: a clause list breaks after its first element, the rest one level deeper",
            written: """
                molecule Card() {
                  uses Badge, Banner, Button, Card, Chip, Divider, Header, Icon, Image, Label, List, Picker, \
                Slider, Toggle
                }

                """,
            canonical: """
                molecule Card() {
                  uses Badge,
                    Banner,
                    Button,
                    Card,
                    Chip,
                    Divider,
                    Header,
                    Icon,
                    Image,
                    Label,
                    List,
                    Picker,
                    Slider,
                    Toggle
                }

                """
        ),
        Case(
            description: "6.6: modifiers after a call's closing brace stand at the call's indent",
            written: """
                screen A() {
                  body {
                    VStack {
                      Text(product.title, role: .title).lineLimit(2)
                    }.padding(.medium)
                  }
                }

                """,
            canonical: """
                screen A() {
                  body {
                    VStack {
                      Text(product.title, role: .title)
                        .lineLimit(2)
                    }
                    .padding(.medium)
                  }
                }

                """
        ),
        Case(
            description: "6.6: an arm stays on its line when it fits, else its statements go below its head",
            written: """
                screen Shirt(size: Size plain) {
                  body {
                    match size {
                      case .small => Text("Small")
                      case .medium, .large => \
                Text("A label long enough that the arm and its statement can't share a line")
                      case .huge =>
                        Text("Huge")
                        Text("Really")
                      case .none => {}
                    }
                  }
                }

                """,
            canonical: """
                screen Shirt(size: Size plain) {
                  body {
                    match size {
                      case .small => Text("Small")
                      case .medium, .large =>
                        Text("A label long enough that the arm and its statement can't share a line")
                      case .huge =>
                        Text("Huge")
                        Text("Really")
                      case .none => {}
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.5: an arm's head that doesn't fit breaks at its patterns, `=>` on the last one's line",
            written: """
                screen A(phase: Phase plain) {
                  body {
                    match phase {
                      case .loadingTheFirstPage, .loadingTheNextPage, .refreshingEverything, \
                .retryingAfterAFailure => Spinner()
                    }
                  }
                }

                """,
            canonical: """
                screen A(phase: Phase plain) {
                  body {
                    match phase {
                      case .loadingTheFirstPage,
                        .loadingTheNextPage,
                        .refreshingEverything,
                        .retryingAfterAFailure =>
                        Spinner()
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.6: an inline block that doesn't fit goes on lines of its own",
            written: """
                screen A() {
                  body {
                    Button("Add") {
                      on tap { addToCart(productIdentifier: productID, quantity: quantity, giftWrap: true, note: note) }
                    }
                  }
                }

                """,
            canonical: """
                screen A() {
                  body {
                    Button("Add") {
                      on tap {
                        addToCart(productIdentifier: productID, quantity: quantity, giftWrap: true, note: note)
                      }
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.6: a member block keeps its groups apart; other lists keep one blank line where one was",
            written: """
                screen A() {
                  state a: integer plain = 0
                  state b: integer plain = 0


                  state c: integer plain = 0
                  action go() {
                    a = 1


                    b = 2
                    c = 3
                  }
                }

                """,
            canonical: """
                screen A() {
                  state a: integer plain = 0
                  state b: integer plain = 0

                  state c: integer plain = 0

                  action go() {
                    a = 1

                    b = 2
                    c = 3
                  }
                }

                """
        ),
        Case(
            description: "6.8: a dangling comment prints after the last item of its list, the file's too",
            written: """
                screen A() {
                  action go() {
                    run()
                      // More later.
                  }
                }
                // The end.

                """,
            canonical: """
                screen A() {
                  action go() {
                    run()
                    // More later.
                  }
                }
                // The end.

                """
        ),
        Case(
            description: "6.9: a block string's lines are one level deeper than the line it opens on",
            written: """
                prompt summarise(lines: list<string> sensitive) -> string max 280 {
                  limits time 20s, tokens 200
                  asks \"""
                      Summarise this conversation:

                      {lines}
                      \"""
                  instructions \"""
                          You summarise a conversation for a person who is in it. Write two plain sentences.
                          \"""
                }

                """,
            canonical: """
                prompt summarise(lines: list<string> sensitive) -> string max 280 {
                  instructions \"""
                    You summarise a conversation for a person who is in it. Write two plain sentences.
                    \"""

                  asks \"""
                    Summarise this conversation:

                    {lines}
                    \"""

                  limits time 20s, tokens 200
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
            description: "6.4: no space inside `[:]`, after a prefix `-`, or before `:` outside a conditional",
            written: """
                func f(a: integer, b: list<string>?) -> integer {
                  let m = [ : ]
                  let n = - a
                  let p = a>0 ? a : n
                  return a
                }

                """,
            canonical: """
                func f(a: integer, b: list<string>?) -> integer {
                  let m = [:]
                  let n = -a
                  let p = a > 0 ? a : n
                  return a
                }

                """
        ),
        Case(
            description: "6.8: a comment above an arm is in the statements of the arm before, up to the next `case`",
            written: """
                screen A(size: Size plain) {
                  body {
                    match size {
                      case .small => Text("Small")
                      // The large one.
                      case .large => Text("Large")
                    }
                  }
                }

                """,
            canonical: """
                screen A(size: Size plain) {
                  body {
                    match size {
                      case .small =>
                        Text("Small")
                        // The large one.
                      case .large => Text("Large")
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.8: a comment in an empty bracket list dangles in it, and the list breaks",
            written: """
                func f( // none yet
                ) -> integer {
                  return 1
                }

                """,
            canonical: """
                func f(
                  // none yet
                ) -> integer {
                  return 1
                }

                """
        ),
        Case(
            description: "6.8: a doc comment above a parameter leads it, and its list breaks",
            written: """
                func f(
                /// The price.
                price: money, count: integer) -> money {
                  return price
                }

                """,
            canonical: """
                func f(
                  /// The price.
                  price: money,
                  count: integer,
                ) -> money {
                  return price
                }

                """
        )
    ]
}
