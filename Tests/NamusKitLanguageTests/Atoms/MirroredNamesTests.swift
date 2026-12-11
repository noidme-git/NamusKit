import NamusKitOnboardingUI
import NamusKitUI
import Testing
@testable import NamusKitLanguage

/// The names the language checks definitions against, which other kits own: the language can't import a Design or
/// Screens kit, so it keeps its own lists, and these tests catch the day one drifts from its owner.
@Suite struct MirroredNamesTests {
    @Test func aSurfaceIsOneOfTheDesignSystemsRoles() {
        let roles = SurfaceRole.allCases.map { String(describing: $0) }
        #expect(Node.Modifiers.surfaceRoles == roles)
    }

    @Test func aThemeFamilyIsOneOfTheDesignSystemsFamilies() {
        #expect(ThemeDefinition.Family.allCases.map(\.rawValue) == Theme.Family.allCases.map(\.rawValue))
    }

    /// Onboarding asks for some of the permissions an action can request; each it asks for must be one the language
    /// knows, by the same name. The language knows more (camera, microphone, Bluetooth), which onboarding doesn't ask.
    @Test func everyPermissionOnboardingAsksForIsOneTheLanguageKnows() {
        let known = Set(SystemPermission.allCases.map(\.rawValue))
        #expect(Set(Permission.allCases.map(\.rawValue)).isSubset(of: known))
    }
}
