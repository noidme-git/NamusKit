extension CanonicalFormatTests {
    /// An empty map whose bracket list breaks (6.5): PrintItem's first line ends with the list's opening bracket, and
    /// the empty map's `:` stays beside it, as in `[:]` (6.4), so that the map is still a map (FP2) and no token is
    /// lost (FP4).
    static let emptyMapCases: [Case] = [
        Case(
            description: "6.5, FP2: an empty map that must break keeps its `:` beside its `[`, and stays a map",
            written: """
                func f() -> map<string, integer> {
                  let a = [ // none yet
                  :]
                  return a
                }

                """,
            canonical: """
                func f() -> map<string, integer> {
                  let a = [:
                    // none yet
                  ]
                  return a
                }

                """
        ),
        Case(
            description: "6.5, FP2: an empty map that is the first list of a long line breaks with its `:` kept",
            written: """
                func f() -> integer {
                  return [:].count + total(first: 1, second: 2, third: 3, fourth: 4, fifth: 5, sixth: 6, seventh: 7, \
                eighth: 8)
                }

                """,
            canonical: """
                func f() -> integer {
                  return [:
                  ].count + total(
                    first: 1,
                    second: 2,
                    third: 3,
                    fourth: 4,
                    fifth: 5,
                    sixth: 6,
                    seventh: 7,
                    eighth: 8,
                  )
                }

                """
        )
    ]
}
