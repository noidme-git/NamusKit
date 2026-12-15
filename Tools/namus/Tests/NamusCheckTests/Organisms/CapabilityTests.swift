import Testing
@testable import NamusCheck

/// Capabilities (spec 8.11.2, 8.12; 0.1 §8): each one the project uses is in `needs`, and the built-in four, like a
/// registered capability that says so, run only from a person's own action. The names of `needs` are capabilities
/// that something registers, and that the project uses. Found at step 5.
struct CapabilityTests {
    /// A library `receipts.nms` with one POST endpoint, `send`, whose call runs `api.send`.
    private static let receipts = "endpoint send() -> integer plain {\n  backend: .api\n  method: .post\n"
        + "  path: \"send\"\n}\n"

    /// The corpus manifest, with `needs` and the names `needs` when there are any.
    private func manifest(needs: String) -> String {
        guard !needs.isEmpty else { return corpusManifest }
        return corpusManifest.replacingOccurrences(of: "  theme: \"plain\"\n",
                                                   with: "  theme: \"plain\"\n\n  needs \(needs)\n")
    }

    /// The screen `Share`: a state `note`, then `members`, then a body of `body`.
    private func share(_ members: String, body: String = "    Text(note)\n") -> String {
        "screen Share() {\n  state note: string plain = \"\"\n\n" + members + "\n  body {\n" + body + "  }\n}\n"
    }

    /// The corpus project with the manifest needing `needs`, the library above and the screen `Share` holding
    /// `members` and a body of `body`, checked with `vocabulary`.
    private func project(
        needs: String, _ members: String, body: String = "    Text(note)\n"
    ) -> [String: String] {
        withCorpus(["app.nms": manifest(needs: needs), "receipts.nms": Self.receipts,
                    "Share.nms": share(members, body: body)])
    }

    /// Where `needle` starts in the screen `Share` holding `members` and a body of `body`.
    private func at(_ needle: String, in members: String, body: String = "    Text(note)\n") -> String {
        "Share.nms " + position(of: needle, in: share(members, body: body))
    }

    /// A button whose tap runs `statement`.
    private func button(_ statement: String) -> String {
        "    Button(\"Go\") {\n      on tap { \(statement) }\n    }\n"
    }

    /// The conformance vocabulary with the capabilities `camera.scan`, which runs only from a person's action, and
    /// `clock.read`, which runs from any event.
    private static let withCapabilities: Vocabulary = {
        var vocabulary = Vocabulary.conformance
        vocabulary.capabilities = [Vocabulary.Capability("camera.scan", needsPersonsAction: true),
                                   Vocabulary.Capability("clock.read")]
        return vocabulary
    }()

    @Test func aCapabilityThatNeedsDoesNotNameIsN0501AtTheCallee() {
        let tap = button("try await share.show(text: note)")
        #expect(firstError(project(needs: "", "", body: tap)) == "N0501 " + at("share.show", in: "", body: tap))
        #expect(firstError(project(needs: "share.show", "", body: tap)) == nil)
        let send = button("try await receipts.send()")
        #expect(firstError(project(needs: "share.show", "", body: send))
            == "N0501 " + at("receipts.send", in: "", body: send))
        #expect(firstError(project(needs: "api.send", "", body: send)) == nil)
        let scan = button("try await camera.scan()")
        #expect(firstError(project(needs: "", "", body: scan), vocabulary: Self.withCapabilities)
            == "N0501 " + at("camera.scan", in: "", body: scan))
    }

    @Test func aBuiltInCapabilityRunsOnlyFromAPersonsAction() {
        let appear = "  on appear {\n    try await share.show(text: note)\n  }\n"
        #expect(firstError(project(needs: "share.show", appear)) == "N0504 " + at("share.show", in: appear))
        let refresh = "  on refresh {\n    try await share.show(text: note)\n  }\n"
        #expect(firstError(project(needs: "share.show", refresh)) == nil)
        let alert = "  alert ask {\n    title: \"Share?\"\n    button \"Share\" { try await share.show(text: note) }\n"
            + "  }\n"
        #expect(firstError(project(needs: "share.show", alert)) == nil)
    }

    @Test func anActionRunFromAnotherEventIsNoPersonsActionNorIsAnyActionItRuns() {
        let send = "  action send() {\n    try await share.show(text: note)\n  }\n\n"
        let start = "  action start() {\n    send()\n  }\n\n"
        let tapped = send + start
        #expect(firstError(project(needs: "share.show", tapped, body: button("start()"))) == nil)
        let appeared = tapped + "  on appear {\n    start()\n  }\n"
        #expect(firstError(project(needs: "share.show", appeared, body: button("start()")))
            == "N0504 " + at("share.show", in: appeared, body: button("start()")))
    }

    @Test func aRegisteredCapabilityRunsFromTheEventsItsRegistrationAllows() {
        let scan = "  on appear {\n    try await camera.scan()\n  }\n"
        #expect(firstError(project(needs: "camera.scan", scan), vocabulary: Self.withCapabilities)
            == "N0504 " + at("camera.scan", in: scan))
        let read = "  on appear {\n    try await clock.read()\n  }\n"
        #expect(firstError(project(needs: "clock.read", read), vocabulary: Self.withCapabilities) == nil)
    }

    @Test func theNamesOfNeedsAreCapabilitiesSomethingRegistersAndTheProjectUses() {
        #expect(firstError(project(needs: "camera.scan", "")) == "N0502 app.nms 9:9")
        #expect(firstError(project(needs: "navigate.go", "")) == "N0319 app.nms 9:9")
        #expect(firstError(project(needs: "api.fetch", "")) == "N0319 app.nms 9:9")
        let unused = checked(project(needs: "share.show", ""))
        #expect(unused.firstError == nil)
        #expect(unused.diagnostics.map(written) == ["N0503 app.nms 9:9"])
    }
}
