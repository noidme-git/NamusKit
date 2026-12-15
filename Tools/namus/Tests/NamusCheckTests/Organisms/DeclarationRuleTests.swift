import Testing
@testable import NamusCheck

/// The rules of declarations (spec 8.8): the property tables, what each declaration and entry requires, the
/// properties that exclude each other, and the bounds of 8.8.4 and 8.8.5 that step 3 of 8.1 finds.
struct DeclarationRuleTests {
    /// The corpus manifest with `old` replaced by `new`.
    private func manifest(_ old: String, _ new: String) -> String {
        corpusManifest.replacingOccurrences(of: old, with: new)
    }

    /// The first error of the corpus project with `app.nms` given as `text`, written as ``written(_:)`` writes it.
    private func manifestError(_ text: String) -> String? {
        firstError(withCorpus(["app.nms": text]))
    }

    /// An endpoint `posts` of the library `feeds`, with `properties`.
    private func endpoint(_ properties: String, parameters: String = "") -> String {
        "endpoint posts(\(parameters)) -> list<string> plain {\n\(properties)}\n"
    }

    /// The first error of the corpus project with the library `feeds.nms` given as `text`.
    private func libraryError(_ text: String) -> String? {
        firstError(withCorpus(["feeds.nms": text]))
    }

    // MARK: - 8.8

    @Test func aPropertyGivenTwiceIsN1104AtTheSecondOnesName() {
        let titles = "screen Titles() {\n  title: \"One\"\n  title: \"Two\"\n\n  Text(\"Titles\")\n}\n"
        #expect(firstError(withCorpus(["Titles.nms": titles])) == "N1104 Titles.nms 3:3")
    }

    @Test func anUnknownScreenPropertyListsComponentTokensAmongTheCandidates() {
        let heading = "screen Heading() {\n  heading: \"Shop\"\n\n  Text(\"Shop\")\n}\n"
        let first = checked(withCorpus(["Heading.nms": heading])).firstError
        #expect(first.map(written) == "N0402 Heading.nms 2:3")
        #expect(first?.candidates.contains("componentTokens") == true)
    }

    // MARK: - 8.8.1 The manifest

    @Test func aManifestWithNoEditionIsN1101AtTheAppsName() {
        #expect(manifestError(manifest("  edition: 1\n", "")) == "N1101 app.nms 1:5")
    }

    @Test func anEditionOtherThan1IsN1102AtTheValue() {
        #expect(manifestError(manifest("edition: 1", "edition: 2")) == "N1102 app.nms 2:12")
    }

    @Test func aRequiredManifestPropertyThatIsMissingIsN0403AtTheAppsName() {
        #expect(manifestError(manifest("  theme: \"plain\"\n", "")) == "N0403 app.nms 1:5")
        #expect(manifestError(manifest("  sourceLocale: \"en\"\n", "")) == "N0403 app.nms 1:5")
    }

    /// The smallest app writes `edition`, `sourceLocale`, `theme`, and `root` (8.8.1): `locales` is then
    /// `[sourceLocale]`, `stringTable` the app's name, and the catalog file may be left out (8.7.3).
    @Test func theSmallestAppIsThreeFiles() {
        let app = "app Hello {\n  edition: 1\n  root: Home()\n  sourceLocale: \"en\"\n  theme: \"plain\"\n}\n"
        var files = withCorpus(["app.nms": app])
        files["Corpus.xcstrings"] = nil
        #expect(firstError(files) == nil)
    }

    /// A property left out takes its value, checked as if written there with the span of the app's name: an app
    /// whose name is no string table's is N0109 at the name, at step 5 (8.8.1, 8.12).
    @Test func aStringTableLeftOutIsTheAppsNameCheckedAtTheName() {
        let name = "Corpus" + String(repeating: "x", count: 27)
        let app = manifest("app Corpus", "app \(name)").replacingOccurrences(of: "  stringTable: \"Corpus\"\n",
                                                                           with: "")
        var files = withCorpus(["app.nms": app])
        files["Corpus.xcstrings"] = nil
        #expect(firstError(files) == "N0109 app.nms 1:5")
        #expect(manifestError(manifest("  stringTable: \"Corpus\"\n", "")) == nil)
    }

    @Test func aRootAndTabsAreN1109AtTheFirstTokenOfWhicheverComesSecond() {
        let tab = "\n  tab home {\n    root: Home()\n    systemImage: \"house\"\n    title: \"Home\"\n  }\n"
        let tabSecond = manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n" + tab)
        #expect(manifestError(tabSecond) == "N1109 app.nms \(position(of: "tab home", in: tabSecond))")
        let rootSecond = manifest("  root: Home()\n", "").replacingOccurrences(
            of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n" + tab + "\n  root: Home()\n")
        #expect(manifestError(rootSecond) == "N1109 app.nms \(position(of: "root: Home()\n\n", in: rootSecond))")
    }

    @Test func neitherARootNorTabsIsN0403AtTheAppsName() {
        #expect(manifestError(manifest("  root: Home()\n", "")) == "N0403 app.nms 1:5")
    }

    @Test func localesThatDoNotHoldTheSourceLocaleAreN0109AtTheListAtStep3() {
        let app = manifest("locales: [\"en\"]", "locales: [\"hi\"]")
        #expect(manifestError(app) == "N0109 app.nms 3:12")
        let later = "type Item {\n  name: strin plain\n}\n"
        #expect(firstError(withCorpus(["app.nms": app, "items.nms": later])) == "N0109 app.nms 3:12")
    }

    @Test func aCapabilityNeededTwiceIsN0109AtTheSecond() {
        let app = manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n\n  needs api.send, api.send\n")
        #expect(manifestError(app) == "N0109 app.nms \(position(of: "api.send", 2, in: app))")
    }

    @Test func anEntryWithoutARequiredPropertyIsN0403AtItsName() {
        let tabs = "\n  tab home {\n    root: Home()\n    title: \"Home\"\n  }\n\n  tab more {\n    root: Home()\n"
            + "    systemImage: \"ellipsis\"\n    title: \"More\"\n  }\n"
        let app = manifest("  root: Home()\n", "").replacingOccurrences(
            of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n" + tabs)
        #expect(manifestError(app) == "N0403 app.nms \(position(of: "home {", in: app))")
        let backend = manifest("    route: .direct\n", "")
        #expect(manifestError(backend) == "N0403 app.nms \(position(of: "api {", in: backend))")
    }

    @Test func aLinkWhoseURLHasAnInterpolationTakesParams() {
        let link = "\n  link help {\n    url: \"https://help.example.com/{topic}\"\n  }\n"
        let app = manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n" + link)
        #expect(manifestError(app) == "N0403 app.nms \(position(of: "help {", in: app))")
    }

    @Test func twoEntriesOfOneWordWithOneNameAreN0318AtTheSecond() {
        let backend = "\n  backend api {\n    baseURL: \"https://api.example.com/v2/\"\n    route: .direct\n  }\n"
        let app = manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n" + backend)
        #expect(manifestError(app) == "N0318 app.nms \(position(of: "api {", 2, in: app))")
    }

    // MARK: - 8.8.2 Screens

    @Test func aScreenWithNoBodyIsN0403AtItsName() {
        let blank = "screen Blank() {\n  state count: integer plain = 0\n}\n"
        #expect(firstError(withCorpus(["Blank.nms": blank])) == "N0403 Blank.nms 1:8")
    }

    @Test func anAlertWithNoTitleOrNoButtonIsN0403AtItsName() {
        let untitled = "screen Ask() {\n  alert gone {\n    message: \"Gone\"\n    button \"OK\"\n  }\n\n"
            + "  Text(\"Ask\")\n}\n"
        #expect(firstError(withCorpus(["Ask.nms": untitled])) == "N0403 Ask.nms 2:9")
        let buttonless = "screen Ask() {\n  alert gone {\n    title: \"Gone\"\n  }\n\n"
            + "  Text(\"Ask\")\n}\n"
        #expect(firstError(withCorpus(["Ask.nms": buttonless])) == "N0403 Ask.nms 2:9")
    }

    @Test func anAlertWithNoButtonIsAnErrorOfStep3() {
        let ask = "screen Ask() {\n  alert gone {\n    title: \"Gone\"\n  }\n\n  Text(\"Ask\")\n}\n"
        let later = "screen Zed() {\n  Text(cuont)\n}\n"
        #expect(firstError(withCorpus(["Ask.nms": ask, "Zed.nms": later])) == "N0403 Ask.nms 2:9")
    }

    @Test func aSecondHandlerOfOneEventIsN1104AtItsEvent() {
        let screen = "screen Twice() {\n  state count: integer plain = 0\n\n  on appear { count = 1 }\n"
            + "  on appear { count = 2 }\n\n  Text(\"Twice\")\n}\n"
        #expect(firstError(withCorpus(["Twice.nms": screen])) == "N1104 Twice.nms 5:6")
    }

    // MARK: - 8.8.4 Records and enumerations

    @Test func aRecordOrAnEnumerationWithNoFieldOrCaseIsN0110AtItsName() {
        #expect(firstError(withCorpus(["items.nms": "type Item {}\n"])) == "N0110 items.nms 1:6")
        #expect(firstError(withCorpus(["kinds.nms": "enum Kind {}\n"])) == "N0110 kinds.nms 1:6")
        #expect(firstError(withCorpus(["boxes.nms": "type Box<T> {}\n"])) == "N0110 boxes.nms 1:6")
    }

    @Test func sixtyFiveFieldsAreN0110AndSixtyFourAreNot() {
        func record(_ count: Int) -> String {
            "type Wide {\n" + (1...count).map { "  f\($0): integer plain\n" }.joined() + "}\n"
        }
        #expect(firstError(withCorpus(["wide.nms": record(65)])) == "N0110 wide.nms 1:6")
        #expect(firstError(withCorpus(["wide.nms": record(64)])) == nil)
    }

    // MARK: - 8.8.5 Endpoints

    @Test func twoOfBackendProviderSocketAndBundledAreN1109AtTheSecondOnesName() {
        let text = endpoint("  bundled: \"offers\"\n  backend: .api\n  method: .get\n  path: \"posts\"\n")
        #expect(libraryError(text) == "N1109 feeds.nms 3:3")
    }

    @Test func anEndpointWithNoneOfThemIsN0403AtItsName() {
        #expect(libraryError(endpoint("  pageSize: 20\n")) == "N0403 feeds.nms 1:10")
    }

    @Test func anEndpointWithABackendTakesAMethodAndAPath() {
        #expect(libraryError(endpoint("  backend: .api\n  path: \"posts\"\n")) == "N0403 feeds.nms 1:10")
        #expect(libraryError(endpoint("  backend: .api\n  method: .get\n")) == "N0403 feeds.nms 1:10")
    }

    @Test func aPropertyItsEndpointDoesNotTakeIsN1109AtItsName() {
        let post = endpoint("  backend: .api\n  method: .post\n  path: \"posts\"\n  pageSize: 20\n")
        #expect(libraryError(post) == "N1109 feeds.nms 5:3")
        let bundled = endpoint("  bundled: \"offers\"\n  timeout: 30s\n")
        #expect(libraryError(bundled) == "N1109 feeds.nms 3:3")
        let socket = endpoint("  socket: .api\n  path: \"live\"\n  method: .get\n")
        #expect(libraryError(socket) == "N1109 feeds.nms 4:3")
        let provider = endpoint("  bundled: \"offers\"\n  path: \"posts\"\n")
        #expect(libraryError(provider) == "N1109 feeds.nms 3:3")
    }

    @Test func aPathSegmentThatIsEmptyADotOrMixedIsN0109AtTheLiteral() {
        for path in ["\"\"", "\"posts/\"", "\"posts/../admin\"", "\"posts/./x\"", "\"posts/x{id}\"", "\"/posts\""] {
            let text = endpoint("  backend: .api\n  method: .get\n  path: \(path)\n", parameters: "id: id plain")
            #expect(libraryError(text) == "N0109 feeds.nms 4:9", "\(path)")
        }
        let whole = endpoint("  backend: .api\n  method: .get\n  path: \"posts/{id}\"\n", parameters: "id: id plain")
        #expect(libraryError(whole) == nil)
    }

    @Test func aSocketsPathHasNoInterpolation() {
        let text = endpoint("  socket: .api\n  path: \"live/{id}\"\n", parameters: "id: id plain")
        #expect(libraryError(text) == "N0109 feeds.nms 3:9")
    }

    @Test func aValueOutsideItsBoundsIsN0110AtTheValue() {
        let base = "  backend: .api\n  method: .get\n  path: \"posts\"\n"
        #expect(libraryError(endpoint(base + "  pageSize: 0\n")) == "N0110 feeds.nms 5:13")
        #expect(libraryError(endpoint(base + "  pageSize: 501\n")) == "N0110 feeds.nms 5:13")
        #expect(libraryError(endpoint(base + "  pageSize: 500\n")) == nil)
        #expect(libraryError(endpoint(base + "  maxResponseBytes: 1023\n")) == "N0110 feeds.nms 5:21")
        #expect(libraryError(endpoint(base + "  maxResponseBytes: 8388609\n")) == "N0110 feeds.nms 5:21")
        #expect(libraryError(endpoint(base + "  maxResponseBytes: 1024\n")) == nil)
        #expect(libraryError(endpoint(base + "  timeout: 0s\n")) == "N0110 feeds.nms 5:12")
        #expect(libraryError(endpoint(base + "  cache: Cache(maxAge: 0s)\n")) == "N0110 feeds.nms 5:24")
    }

    @Test func aProviderTheVocabularyDoesNotRegisterIsN0314AtTheValue() {
        #expect(libraryError(endpoint("  provider: \"posts\"\n")) == "N0314 feeds.nms 2:13")
    }

    @Test func aBundledNameOfAnotherFormIsN0109() {
        #expect(libraryError(endpoint("  bundled: \"offers.json\"\n")) == "N0109 feeds.nms 2:12")
        #expect(libraryError(endpoint("  bundled: \"Offers\"\n")) == "N0109 feeds.nms 2:12")
        #expect(libraryError(endpoint("  bundled: \"offers-2\"\n")) == nil)
    }

    @Test func aNameInThePathQueryOrBodyThatIsNoParameterIsN0407WithTheParameters() {
        let text = endpoint("  backend: .api\n  method: .post\n  path: \"posts\"\n  body: [\"id\": idd]\n",
                            parameters: "id: id plain")
        let first = checked(withCorpus(["feeds.nms": text])).firstError
        #expect(first.map(written) == "N0407 feeds.nms 5:16")
        #expect(first?.candidates == ["id"])
    }

    // MARK: - 8.8.6 Sources

    @Test func aSourceOfAnEndpointThatIsNoSourceEndpointIsN1107AtTheCallee() {
        let posting = "endpoint send(text: string plain) -> integer plain {\n  backend: .api\n  method: .post\n"
            + "  path: \"posts\"\n}\n"
        let feed = "screen Feed() {\n  source posts: loadable<integer> = posting.send(text: \"hi\")\n\n"
            + "  Text(\"Feed\")\n}\n"
        #expect(firstError(withCorpus(["posting.nms": posting, "Feed.nms": feed])) == "N1107 Feed.nms 2:37")
    }

    /// A library `feeds.nms` with the source endpoint `posts`, which gives `list<string>`.
    private static let feeds = "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n"
        + "  path: \"posts\"\n}\n"

    /// A source's type may be left out (8.8.6): it is `loadable<T>`, with `T` the endpoint's result type, so its
    /// value is matched and read as the endpoint gives it.
    @Test func aSourceWhoseTypeIsLeftOutHasTheTypeOfItsEndpoint() {
        let feed = "screen Feed() {\n  source posts = feeds.posts()\n\n  match posts {\n"
            + "    case .loaded(rows) =>\n      if count(rows) > 0 {\n        Text(\"Some\")\n      }\n"
            + "    case _ => ProgressView()\n  }\n}\n"
        #expect(firstError(withCorpus(["feeds.nms": Self.feeds, "Feed.nms": feed])) == nil)
    }

    /// A written type MUST be the type the endpoint gives: another is N0401 at the type (8.8.6).
    @Test func aWrittenSourceTypeThatIsNotTheEndpointsIsN0401AtTheType() {
        let feed = { (type: String) in
            "screen Feed() {\n  source posts: \(type) = feeds.posts()\n\n  Text(\"Feed\")\n}\n"
        }
        #expect(firstError(withCorpus(["feeds.nms": Self.feeds, "Feed.nms": feed("loadable<string>")]))
            == "N0401 Feed.nms 2:17")
        #expect(firstError(withCorpus(["feeds.nms": Self.feeds, "Feed.nms": feed("loadable<list<string>>")])) == nil)
    }

    /// A source that sends a sensitive value reads a sensitive result (8.8.6): with the endpoint's result marked
    /// `plain`, each sensitive argument is N0505 at its expression; marked `sensitive`, the project is accepted.
    @Test func aSourceThatSendsASensitiveValueToAPlainResultIsN0505AtTheArgument() {
        let manifest = corpusManifest.replacingOccurrences(of: "  backend api {", with: "  backend vault {\n"
            + "    allowsSensitive: true\n    baseURL: \"https://vault.example.com/v1/\"\n    route: .direct\n  }\n\n"
            + "  backend api {")
        let notes = { (mark: String) in
            "endpoint tags(noteID: id sensitive) -> list<string> \(mark) {\n  backend: .vault\n  method: .get\n"
                + "  path: \"notes/{noteID}/tags\"\n}\n"
        }
        let note = "screen Note(noteID: id sensitive) {\n  source tags = notes.tags(noteID: noteID)\n\n"
            + "  Text(\"Note\")\n}\n"
        #expect(firstError(withCorpus(["app.nms": manifest, "notes.nms": notes("plain"), "Note.nms": note]))
            == "N0505 Note.nms 2:36")
        #expect(firstError(withCorpus(["app.nms": manifest, "notes.nms": notes("sensitive"), "Note.nms": note]))
            == nil)
    }
}
