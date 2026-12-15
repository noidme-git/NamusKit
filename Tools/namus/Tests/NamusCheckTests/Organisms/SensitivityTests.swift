import Testing
@testable import NamusCheck

/// Sensitive values (spec 8.6, 8.12; 0.1 §4, §15): a sensitive value flows only where the table of 0.1 §15 allows
/// it, the status values of a sensitive source are sensitive, and a sensitive decision decides the writes and effects
/// of its block or arm, through handlers, action calls, alerts and the components it draws.
struct SensitivityTests {
    /// The corpus manifest with `needs api.send, link.open`, a backend `vault` that allows sensitive values beside
    /// `api`, which doesn't, and a link `help`.
    private static let manifest = corpusManifest
        .replacingOccurrences(of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n\n  needs api.send, link.open\n")
        .replacingOccurrences(of: "\n}\n", with: "\n\n  backend vault {\n    allowsSensitive: true\n"
            + "    baseURL: \"https://vault.example.com/v1/\"\n    route: .direct\n  }\n\n  link help {\n"
            + "    params: [\"topic\": .string]\n    url: \"https://help.example.com/{topic}\"\n  }\n}\n")

    /// A library `clinic.nms`: a record with a sensitive field, a sensitive source endpoint `record`, a plain one
    /// `news` that pages, and two POST endpoints that take a sensitive note, on `api` and on `vault`.
    private static let clinic = "type Record {\n  note: string sensitive\n}\n\n"
        + "endpoint record() -> Record sensitive {\n  backend: .api\n  method: .get\n  path: \"record\"\n}\n\n"
        + "endpoint news() -> list<string> plain {\n  backend: .api\n  method: .get\n  path: \"news\"\n"
        + "  pageSize: 20\n}\n\n"
        + "endpoint ping(note: string sensitive) -> integer plain {\n  backend: .api\n  method: .post\n"
        + "  path: \"ping\"\n  body: [\"note\": note]\n}\n\n"
        + "endpoint save(note: string sensitive) -> integer plain {\n  backend: .vault\n  method: .post\n"
        + "  path: \"notes\"\n  body: [\"note\": note]\n}\n"

    /// The screen `Step`, whose one parameter has the mark `mark`.
    private static func step(_ mark: String) -> String {
        "screen Step(number: integer \(mark)) {\n  Text(\"Step {number}\")\n}\n"
    }

    /// The corpus project with the manifest and the library above, `Step` with a plain parameter, and `files`.
    private func project(_ files: [String: String]) -> [String: String] {
        withCorpus(["app.nms": Self.manifest, "clinic.nms": Self.clinic, "Step.nms": Self.step("plain")]
            .merging(files) { $1 })
    }

    /// The screen `Notes` with `members` before a root view of `body`.
    private func notes(_ members: String, body: String = "  Text(\"Notes\")\n") -> String {
        "screen Notes(visit: string sensitive) {\n" + members + "\n" + body + "}\n"
    }

    /// A button whose tap runs `statement`, in the block of `if visit != ""` when `decided`.
    private func button(_ statement: String, decided: Bool = true) -> String {
        let button = "    Button(\"Go\") {\n      on tap { \(statement) }\n    }\n"
        return decided ? "  if visit != \"\" {\n" + button + "    }\n" : button
    }

    /// The first error of the project with `Notes` holding `members` and a root view of `body`.
    private func firstError(_ members: String, body: String) -> String? {
        NamusCheckTests.firstError(project(["Notes.nms": notes(members, body: body)]))
    }

    /// Where `needle` starts in `Notes` holding `members` and a root view of `body`.
    private func at(_ needle: String, _ occurrence: Int = 1, in members: String, body: String) -> String {
        "Notes.nms " + position(of: needle, occurrence, in: notes(members, body: body))
    }

    @Test func aSensitiveValueWrittenToPlainStateIsN0505AtTheValueAStep5Rule() {
        let members = "  state draft: string sensitive = \"\"\n  state copy: string plain = \"\"\n\n"
            + "  action keep() {\n    copy = draft\n  }\n"
        let body = button("keep()", decided: false)
        let checked = checked(project(["Notes.nms": notes(members, body: body)]))
        #expect(checked.firstError.map(written) == "N0505 " + at("draft\n", in: members, body: body))
        #expect(checked.ofStep5.contains { $0.code == .sensitiveFlow })
        let sensitive = members.replacingOccurrences(of: "copy: string plain", with: "copy: string sensitive")
        #expect(firstError(sensitive, body: body) == nil)
        let operators = members.replacingOccurrences(of: "copy = draft", with: "copy = draft != \"\" ? \"a\" : \"b\"")
        #expect(firstError(operators, body: body) == "N0505 " + at("draft != ", in: operators, body: body))
    }

    @Test func theStatusValuesOfASensitiveSourceAreSensitiveAStep3Rule() {
        let diary = "endpoint entries() -> list<string> sensitive {\n  backend: .api\n  method: .get\n"
            + "  path: \"entries\"\n  pageSize: 20\n}\n"
        let screen = "screen Journal() {\n  source entries: loadable<list<string>> = diary.entries()\n"
            + "  state hasOlder: bool plain = false\n\n  action check() {\n    hasOlder = entries.hasMore\n  }\n\n"
            + "  Button(\"Check\") {\n    on tap { check() }\n  }\n}\n"
        let checked = checked(project(["diary.nms": diary, "Journal.nms": screen]))
        #expect(checked.firstError.map(written) == "N0505 Journal.nms " + position(of: "entries.hasMore", in: screen))
        #expect(!checked.ofStep5.contains { $0.code == .sensitiveFlow })
        let plain = diary.replacingOccurrences(of: "list<string> sensitive", with: "list<string> plain")
        #expect(NamusCheckTests.firstError(project(["diary.nms": plain, "Journal.nms": screen])) == nil)
    }

    @Test func aSensitiveArgumentToAPlainParameterIsN0505AtTheArgument() {
        let visits = "  state visits: integer sensitive = 0\n"
        let push = button("navigate.push(Step(number: visits))", decided: false)
        #expect(firstError(visits, body: push) == "N0505 " + at("visits))", in: visits, body: push))
        let card = "component Card(text: string plain) {\n  Text(text)\n}\n"
        let drawn = "  Card(text: visit)\n"
        #expect(NamusCheckTests.firstError(project(["Card.nms": card, "Notes.nms": notes("", body: drawn)]))
            == "N0505 " + at("visit)", in: "", body: drawn))
        let marked = card.replacingOccurrences(of: "string plain", with: "string sensitive")
        #expect(NamusCheckTests.firstError(project(["Card.nms": marked, "Notes.nms": notes("", body: drawn)])) == nil)
    }

    @Test func aSensitiveArgumentGoesOnlyToABackendThatAllowsSensitiveValuesAndNeverToALink() {
        let ping = button("await clinic.ping(note: visit)", decided: false)
        #expect(firstError("", body: ping) == "N0505 " + at("visit)", in: "", body: ping))
        #expect(firstError("", body: button("await clinic.save(note: visit)", decided: false)) == nil)
        let link = button("await link.open(.help, topic: visit)", decided: false)
        #expect(firstError("", body: link) == "N0505 " + at("visit)", in: "", body: link))
    }

    @Test func aSensitiveConditionDecidesTheStatementsOfItsBlock() {
        let members = "  state flagged: bool plain = false\n\n  action check() {\n    if visit != \"\" {\n"
            + "      flagged = true\n    }\n  }\n"
        let body = button("check()", decided: false)
        #expect(firstError(members, body: body) == "N0505 " + at("flagged = true", in: members, body: body))
        let sensitive = members.replacingOccurrences(of: "bool plain", with: "bool sensitive")
        #expect(firstError(sensitive, body: body) == nil)
        let plainCondition = members.replacingOccurrences(of: "visit != \"\"", with: "!flagged")
        #expect(firstError(plainCondition, body: body) == nil)
    }

    @Test func aDecisionDecidesThroughHandlersActionCallsAndAlerts() {
        let state = "  state visits: integer plain = 0\n"
        let tap = button("visits = visits + 1")
        #expect(firstError(state, body: tap) == "N0505 " + at("visits = visits", in: state, body: tap))
        let action = state + "\n  action log() {\n    do {\n      await clinic.save(note: visit)\n    } catch {\n"
            + "      visits = 1\n    }\n  }\n"
        let log = button("log()")
        #expect(firstError(action, body: log) == "N0505 " + at("visits = 1", in: action, body: log))
        #expect(firstError(action, body: button("log()", decided: false)) == nil)
        let alert = state + "\n  alert ask {\n    title: \"Log it?\"\n    button \"Log\" { visits = 2 }\n  }\n"
        let show = button("alert.show(ask)")
        #expect(firstError(alert, body: show) == "N0505 " + at("visits = 2", in: alert, body: show))
        #expect(firstError("", body: button("await link.open(.help, topic: \"visits\")"))
            == "N0505 " + at("link.open", in: "", body: button("await link.open(.help, topic: \"visits\")")))
        #expect(firstError("", body: button("await clinic.save(note: \"x\")")) == nil)
        #expect(firstError("", body: button("await clinic.ping(note: \"x\")"))
            == "N0505 " + at("clinic.ping", in: "", body: button("await clinic.ping(note: \"x\")")))
    }

    @Test func aDecisionDecidesTheComponentsItDrawsAtTheirCall() {
        let next = "component Next() {\n  Button(\"Next\") {\n    on tap { navigate.push(Step(number: 2)) }\n  }\n}\n"
        let panel = "component Panel() {\n  VStack {\n    Next()\n  }\n}\n"
        let drawn = "  if visit != \"\" {\n    Panel()\n  }\n"
        let files = ["Next.nms": next, "Panel.nms": panel, "Notes.nms": notes("", body: drawn)]
        #expect(NamusCheckTests.firstError(project(files)) == "N0505 " + at("Panel()", in: "", body: drawn))
        let sensitiveStep = files.merging(["Step.nms": Self.step("sensitive")]) { $1 }
        #expect(NamusCheckTests.firstError(project(sensitiveStep)) == nil)
        let undecided = files.merging(["Notes.nms": notes("", body: "  Panel()\n")]) { $1 }
        #expect(NamusCheckTests.firstError(project(undecided)) == nil)
    }

    /// The value of a `disabled` modifier decides the call it modifies, with its block (8.6): a disabled node takes
    /// no input, so its handlers run only when that value lets them, and a component it draws is decided at its
    /// call.
    @Test func aSensitiveDisabledValueDecidesTheCallItModifies() {
        let state = "  state visits: integer plain = 0\n"
        let tap = "  Button(\"Go\") {\n    on tap { visits = visits + 1 }\n  }\n    .disabled(visit == \"\")\n"
        #expect(firstError(state, body: tap) == "N0505 " + at("visits = visits", in: state, body: tap))
        let plain = tap.replacingOccurrences(of: "visit == \"\"", with: "visits > 3")
        #expect(firstError(state, body: plain) == nil)
        let next = "component Next() {\n  Button(\"Next\") {\n    on tap { navigate.push(Step(number: 2)) }\n  }\n}\n"
        let drawn = "  Next()\n    .disabled(visit == \"\")\n"
        let files = ["Next.nms": next, "Notes.nms": notes("", body: drawn)]
        #expect(NamusCheckTests.firstError(project(files)) == "N0505 " + at("Next()", in: "", body: drawn))
    }

    @Test func aDecisionMadeOnlyFromASourceAllowsItsOwnReloadAndNextPage() {
        func visit(_ arm: String) -> String {
            "screen Visit() {\n  source record: loadable<Record> = clinic.record()\n"
                + "  source news: loadable<list<string>> = clinic.news()\n\n  match record {\n"
                + "    case .loading => ProgressView()\n    case .empty => Text(\"No record\")\n"
                + "    case .failed =>\n      Button(\"Try again\") {\n        on tap { \(arm) }\n      }\n"
                + "    case .loaded(r) => Text(r.note)\n  }\n}\n"
        }
        #expect(NamusCheckTests.firstError(project(["Visit.nms": visit("await data.reload(record)")])) == nil)
        let news = visit("await data.reload(news)")
        #expect(NamusCheckTests.firstError(project(["Visit.nms": news]))
            == "N0505 Visit.nms " + position(of: "data.reload", in: news))
    }
}
