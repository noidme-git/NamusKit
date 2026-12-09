import NamusKitCore
import Testing
@testable import NamusKitOnboardingUI

#if os(macOS)
@Suite("A model made without the sources its flow needs stops the process")
struct OnboardingModelPreconditionTests {
    @Test("Two sources for one permission stop the process")
    func duplicateSourcesTrap() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                _ = OnboardingModel(
                    policy: OnboardingPolicy(steps: [.permission(.location)]),
                    permissions: [ScriptedPermissionSource(.location), ScriptedPermissionSource(.location)],
                    store: InMemoryKeyValueStore()
                )
            }
        }
    }

    @Test("A permission step without a source stops the process")
    func missingSourceTraps() async {
        await #expect(processExitsWith: .failure) {
            await MainActor.run {
                _ = OnboardingModel(
                    policy: OnboardingPolicy(steps: [.welcome, .permission(.contacts)]),
                    permissions: [ScriptedPermissionSource(.location)],
                    store: InMemoryKeyValueStore()
                )
            }
        }
    }
}
#endif
