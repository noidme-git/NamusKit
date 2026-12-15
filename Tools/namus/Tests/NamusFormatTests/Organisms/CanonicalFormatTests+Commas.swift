// The cases of ``CanonicalFormatTests`` about trailing commas (6.2 rule 2): a list on one line has none, whichever
// CommaList of 3.3 it is, so a trailing comma there is a second spelling the format removes.
extension CanonicalFormatTests {
    static let commaCases: [Case] = [
        Case(
            description: "6.2: type parameters, type arguments and a function type's parameters on one line have no "
                + "trailing comma",
            written: """
                func first<T: ordered,>(items: list<T,>, keep: (T,) -> bool) -> T? {
                  return items[0]
                }

                """,
            canonical: """
                func first<T: ordered>(items: list<T>, keep: (T) -> bool) -> T? {
                  return items[0]
                }

                """
        ),
        Case(
            description: "6.2: an `on` handler's payload names on one line have no trailing comma",
            written: """
                screen A() {
                  body {
                    List(rows) {
                      on select(item, index,) { open(item) }
                    }
                  }
                }

                """,
            canonical: """
                screen A() {
                  body {
                    List(rows) {
                      on select(item, index) { open(item) }
                    }
                  }
                }

                """
        ),
        Case(
            description: "6.2: a pattern's names on one line have no trailing comma",
            written: """
                screen A() {
                  body {
                    match phase {
                      case .failed(reason,) => Text(reason)
                      case _ => {}
                    }
                  }
                }

                """,
            canonical: """
                screen A() {
                  body {
                    match phase {
                      case .failed(reason) => Text(reason)
                      case _ => {}
                    }
                  }
                }

                """
        )
    ]
}
