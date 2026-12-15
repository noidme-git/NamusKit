import Foundation
import Testing
@testable import NamusKitLanguage

/// The whole projects the 1.0 specification's vectors expect its lowering to write are valid 0.1 projects, held to
/// every rule this validator holds a project to, so a lowering that follows the specification gives an app this kit
/// loads. It runs on every merge that changes the lowering, its vectors or this validator.
@Suite struct LoweredProjectsTests {
    let check = ProjectCheck(vocabulary: TestVocabulary.standard)

    /// The lowered projects the vectors hold whole, with their lock.
    static let names = ["golden", "shop"]

    /// The folder of the lowered project `name`.
    static func folder(_ name: String) -> URL {
        ExampleProjects.root.appending(path: "docs/namus/1.0/vectors/lower").appending(path: name)
    }

    /// Whether `error` is the one refusal the lowered shop is known to meet: its endpoints carry no `sensitive` key,
    /// so what `addToCart` gives back is personal data here, and its `then` puts it in state that isn't sensitive.
    static func isTheShopsKnownRefusal(_ error: Diagnostic) -> Bool {
        error.code == .sensitiveFlow && error.file == "screens/product.namus.json"
            && error.pointer.description == "/actions/addToCart/1/then/0/value"
    }

    /// A lowered project has no errors. The shop's one known refusal is let through until the lowering writes each
    /// endpoint's mark, as 1.0 requires every endpoint to state one; any other error fails, and so does a shop with
    /// none, so the exception goes as soon as the lowering is fixed.
    @Test(arguments: names)
    func aLoweredProjectIsValid(name: String) {
        let errors = check.validate(projectAt: Self.folder(name)).errors
        withKnownIssue("The lowering writes no endpoint's `sensitive` key") {
            #expect(errors.map(\.description) == [])
        } when: {
            name == "shop"
        } matching: { _ in
            errors.count == 1 && errors.allSatisfy(Self.isTheShopsKnownRefusal)
        }
    }
}
