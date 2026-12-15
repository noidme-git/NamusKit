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

    /// A lowered project has no errors. Each endpoint states its result's mark as its `sensitive` key, as the 1.0
    /// lowering writes it, so what `api.send` gives back is personal data only where that mark makes it so.
    @Test(arguments: names)
    func aLoweredProjectIsValid(name: String) {
        let errors = check.validate(projectAt: Self.folder(name)).errors
        #expect(errors.map(\.description) == [])
    }
}
