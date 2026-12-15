import Testing
@testable import NamusCheck

/// Views (spec 8.10): content and names for VoiceOver (8.10.1), one view where one goes (8.10.2), and every case of
/// a `match` once (8.10.5).
struct ViewRuleTests {
    /// The library `sizes.nms`, with a closed enumeration of two cases.
    private static let sizes = "enum Size {\n  case small\n  case large\n}\n"

    /// A library `feeds.nms` with a source endpoint `posts`.
    private static let feeds = "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n"
        + "  path: \"posts\"\n}\n"

    /// The corpus project with a screen `View` whose parameters are `parameters`, whose members are `members`,
    /// whose body holds `body`, and with `files` beside it.
    private func view(
        _ body: String, parameters: String = "", members: String = "", files: [String: String] = [:]
    ) -> [String: String] {
        var project = withCorpus(files)
        project["View.nms"] = "screen View(\(parameters)) {\n\(members)\(body)}\n"
        return project
    }

    // MARK: - 8.10.1 Calls in a view

    @Test func anAtomWithNeitherChildrenNorAContentSlotGivenViewsIsN0412AtTheFirst() {
        let body = "  Text(\"Outer\") {\n    Text(\"Inner\")\n  }\n"
        #expect(firstError(view(body)) == "N0412 View.nms 3:5")
    }

    @Test func anAtomThatNeedsANameForVoiceOverAndGetsNoneIsN0608AtItsCallee() {
        #expect(firstError(view("  RatingSymbol(fill: 1)\n")) == "N0608 View.nms 2:3")
        #expect(firstError(view("  RatingSymbol(fill: 1)\n    .a11y(label: \"\")\n")) == "N0608 View.nms 2:3")
        #expect(firstError(view("  Icon(systemImage: \"star\", name: \"\")\n")) == "N0608 View.nms 2:3")
        #expect(firstError(view("  Icon(systemImage: \"star\", name: verbatim(\"\"))\n")) == "N0608 View.nms 2:3")
    }

    @Test func aNameFromItsPropertyItsLabelOrHiddenIsEnough() {
        #expect(firstError(view("  RatingSymbol(fill: 1)\n    .a11y(label: \"Four stars\")\n")) == nil)
        #expect(firstError(view("  RatingSymbol(fill: 1)\n    .a11y(hidden: true)\n")) == nil)
        #expect(firstError(view("  Icon(systemImage: \"star\", name: \"Star\")\n")) == nil)
        let named = view("  Icon(systemImage: \"star\", name: label)\n", parameters: "label: string plain")
        #expect(firstError(named) == nil)
    }

    @Test func anEmptyOrALongVerbatimIsN0110AtStep5() {
        #expect(firstError(view("  Text(verbatim(\"\"))\n")) == "N0110 View.nms 2:17")
        let long = String(repeating: "a", count: 201)
        #expect(firstError(view("  Text(verbatim(\"\(long)\"))\n")) == "N0110 View.nms 2:17")
        #expect(firstError(view("  Text(verbatim(\"\(long.dropLast())\"))\n")) == nil)
    }

    // MARK: - 8.10.2 One view

    @Test func aPlaceForOneViewWithNoneIsN0403AtItsOpeningBrace() {
        let bottom = "  Text(\"Page\")\n\n  bottom {\n  }\n"
        #expect(firstError(view(bottom)) == "N0403 View.nms 4:10")
        let slot = "  ListRow(\"Row\") {\n    slot trailing {\n    }\n  }\n"
        #expect(firstError(view(slot)) == "N0403 View.nms 3:19")
    }

    /// A root view stands bare among the members, so it has no `{` of its own: a screen whose root view draws
    /// nothing is N0403 at its name (8.10.2), whether it holds no view statement or only ones that give no node.
    @Test func aScreenWhoseRootViewDrawsNothingIsN0403AtItsName() {
        #expect(firstError(withCorpus(["Bare.nms": "screen Bare() {\n}\n"])) == "N0403 Bare.nms 1:8")
        let empty = "  if flag {\n  }\n"
        #expect(firstError(view(empty, members: "  state flag: bool plain = false\n\n")) == "N0403 View.nms 1:8")
    }

    @Test func aSecondViewWhereOneGoesIsD25AtTheStatementThatGivesIt() {
        #expect(firstError(view("  Text(\"One\")\n  Text(\"Two\")\n")) == "N1901 View.nms 3:3")
        let branches = "  if flag {\n    Text(\"On\")\n  } else {\n    Text(\"Off\")\n  }\n"
        let state = "  state flag: bool plain = false\n\n"
        #expect(firstError(view(branches, members: state)) == "N1901 View.nms 7:5")
        #expect(firstError(view("  if flag {\n    Text(\"On\")\n  }\n", members: state)) == nil)
        let rows = "  List {\n    for name in names key name {\n      Text(name)\n      Text(name)\n"
            + "    }\n  }\n"
        #expect(firstError(view(rows, parameters: "names: list<string> plain")) == "N1901 View.nms 5:7")
    }

    @Test func aComponentWithNoRootViewIsN0403AtItsName() {
        #expect(firstError(withCorpus(["Blank.nms": "component Blank() {\n}\n"])) == "N0403 Blank.nms 1:11")
    }

    @Test func anArmOfASourceMatchThatGivesNoNodeIsN0403AtItsArrow() {
        let body = "  match posts {\n    case .loading => ProgressView()\n    case .empty => if flag {\n"
            + "    }\n    case .failed => Text(\"Failed\")\n"
            + "    case .loaded(xs) => Badge(count: count(xs))\n  }\n"
        let members = "  source posts: loadable<list<string>> = feeds.posts()\n  state flag: bool plain = false\n\n"
        #expect(firstError(view(body, members: members, files: ["feeds.nms": Self.feeds])) == "N0403 View.nms 7:17")
    }

    @Test func aMatchWhoseArmsEachDrawIsD25WhereOneViewGoes() {
        let body = "  match size {\n    case .small => Text(\"Small\")\n"
            + "    case .large => Text(\"Large\")\n  }\n"
        let files = ["sizes.nms": Self.sizes]
        #expect(firstError(view(body, parameters: "size: Size plain", files: files)) == "N1901 View.nms 4:20")
        let inStack = "  VStack {\n" + body + "    }\n"
        #expect(firstError(view(inStack, parameters: "size: Size plain", files: files)) == nil)
    }

    // MARK: - 8.10.4 `for`

    /// The parameters of a screen with two lists: strings and integers.
    private static let lists = "rows: list<string> plain, cols: list<integer> plain"

    /// A `List` whose `for` is `head` and whose row is `row`.
    private func rows(_ head: String, _ row: String) -> String {
        "  List {\n    \(head) {\n      \(row)\n    }\n  }\n"
    }

    @Test func aPositionMayHaveAnyNameAndOnlyTheElementIsHeldToTheRootNames() {
        // The position lowers to `index` whatever it is named (9.2), so only the element's name is D28.
        let named = rows("for r, index in rows key r", "Text(\"{index} {r}\")")
        #expect(firstError(view(named, parameters: Self.lists)) == nil)
        let element = rows("for index in rows key index", "Text(\"{index}\")")
        #expect(firstError(view(element, parameters: Self.lists)) == "N1901 View.nms 3:9")
    }

    @Test func theSpecsForWithAPositionNamedIndexIsAccepted() {
        let line = "type Line {\n  id: id plain\n  text: string plain\n}\n"
        let body = rows("for line, index in lines key line.id", "Text(\"{index} {line.text}\")")
        #expect(firstError(view(body, parameters: "lines: list<Line> plain", files: ["records.nms": line])) == nil)
    }

    @Test func aKeyThatIsNoIDStringOrIntegerIsN0401AtTheKey() {
        for key in ["true", "rows", "1.5"] {
            let body = rows("for r in rows key \(key)", "Text(\"{r}\")")
            #expect(firstError(view(body, parameters: Self.lists)) == "N0401 View.nms 3:23", "key \(key)")
        }
        #expect(firstError(view(rows("for c in cols key c", "Text(\"{c}\")"), parameters: Self.lists)) == nil)
    }

    @Test func aNestedForThatReadsThePositionOfAnEnclosingOneIsD28AtTheName() {
        func nested(_ key: String, _ row: String) -> String {
            "  List {\n    for r, i in rows key r {\n      VStack {\n        for c in cols key \(key) {\n"
                + "          \(row)\n        }\n      }\n    }\n  }\n"
        }
        let inRow = nested("c", "Text(\"{i} {c}\")")
        #expect(firstError(view(inRow, parameters: Self.lists)) == "N1901 View.nms 6:18")
        let inKey = nested("i", "Text(\"{r} {c}\")")
        #expect(firstError(view(inKey, parameters: Self.lists)) == "N1901 View.nms 5:27")
        let element = nested("c", "Text(\"{r} {c}\")")
        let outer = element.replacingOccurrences(of: "for r, i in", with: "for r in")
        #expect(firstError(view(outer, parameters: Self.lists)) == nil)
    }

    @Test func aToolbarStatementThatIsNoToolbarItemIsN1107() {
        let screen = "screen Tools() {\n  Text(\"Tools\")\n\n  toolbar {\n    Text(\"Tool\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Tools.nms": screen])) == "N1107 Tools.nms 5:5")
    }

    // MARK: - 8.10.5 match

    @Test func aCaseNoArmMatchesIsN1202AtMatch() {
        let body = "  match size {\n    case .small => Text(\"Small\")\n  }\n"
        let first = checked(view(body, parameters: "size: Size plain", files: ["sizes.nms": Self.sizes])).firstError
        #expect(first.map(written) == "N1202 View.nms 2:3")
        #expect(first?.message.contains("`.large`") == true)
    }

    @Test func aCaseMatchedAboveIsN1203AtThePattern() {
        let twice = "  VStack {\n    match size {\n      case .small => Text(\"Small\")\n"
            + "      case .large, .small => Text(\"Other\")\n    }\n  }\n"
        let files = ["sizes.nms": Self.sizes]
        #expect(firstError(view(twice, parameters: "size: Size plain", files: files)) == "N1203 View.nms 5:20")
        let after = "  VStack {\n    match size {\n      case _ => Text(\"Any\")\n"
            + "      case .small => Text(\"Small\")\n    }\n  }\n"
        #expect(firstError(view(after, parameters: "size: Size plain", files: files)) == "N1203 View.nms 5:12")
        let every = "  VStack {\n    match size {\n      case .small => Text(\"Small\")\n"
            + "      case .large => Text(\"Large\")\n      case _ => Text(\"Other\")\n    }\n  }\n"
        #expect(firstError(view(every, parameters: "size: Size plain", files: files)) == "N1203 View.nms 6:12")
    }

    @Test func aMatchOverAnOpenEnumerationEndsWithAWildcard() {
        let cases = ["title", "headline", "body", "secondary", "caption"]
        let arms = cases.map { "      case .\($0) => Text(\"\($0)\")\n" }.joined()
        let open = "  VStack {\n    match role {\n" + arms + "      }\n  }\n"
        #expect(firstError(view(open, parameters: "role: TextRole plain")) == "N1202 View.nms 3:5")
        let closed = "  VStack {\n    match role {\n" + arms + "        case _ => Text(\"Other\")\n    }\n  }\n"
        #expect(firstError(view(closed, parameters: "role: TextRole plain")) == nil)
    }

    @Test func everyPhaseOfASourceIsMatched() {
        let body = "  match posts {\n    case .loading => ProgressView()\n    case .empty => Text(\"None\")\n"
            + "    case .loaded(xs) => Badge(count: count(xs))\n  }\n"
        let members = "  source posts: loadable<list<string>> = feeds.posts()\n\n"
        let first = checked(view(body, members: members, files: ["feeds.nms": Self.feeds])).firstError
        #expect(first.map(written) == "N1202 View.nms 4:3")
        #expect(first?.message.contains("`.failed`") == true)
    }

    @Test func aPatternThatNamesWhatItCannotIsN0409AtThePattern() {
        let files = ["sizes.nms": Self.sizes, "feeds.nms": Self.feeds]
        let enumeration = "  VStack {\n    match size {\n      case .small(s) => Text(\"Small\")\n"
            + "      case .large => Text(\"Large\")\n    }\n  }\n"
        #expect(firstError(view(enumeration, parameters: "size: Size plain", files: files)) == "N0409 View.nms 4:12")
        let members = "  source posts: loadable<list<string>> = feeds.posts()\n\n"
        let several = "  match posts {\n    case .loading, .empty => ProgressView()\n"
            + "    case .failed(k), .loaded(xs) => Text(\"Some\")\n  }\n"
        #expect(firstError(view(several, members: members, files: files)) == "N0409 View.nms 6:10")
        let two = "  match posts {\n    case .loading, .empty, .failed => ProgressView()\n"
            + "    case .loaded(a, b) => Text(\"Some\")\n  }\n"
        #expect(firstError(view(two, members: members, files: files)) == "N0409 View.nms 6:10")
        let phase = "  match posts {\n    case .loading(x) => ProgressView()\n"
            + "    case .empty, .failed => Text(\"None\")\n    case .loaded => Text(\"Some\")\n  }\n"
        #expect(firstError(view(phase, members: members, files: files)) == "N0409 View.nms 5:10")
    }
}
