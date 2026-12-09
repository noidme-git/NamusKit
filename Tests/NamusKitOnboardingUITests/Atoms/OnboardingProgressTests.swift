import Foundation
import Testing
@testable import NamusKitOnboardingUI

@Suite("Progress remembers each step done, and survives being saved and read back")
struct OnboardingProgressTests {
    @Test("A new progress has nothing done")
    func newProgress() {
        let progress = OnboardingProgress()
        #expect(!progress.isFinished)
        #expect(!progress.hasBegun)
        #expect(progress.outcome(of: .welcome) == nil)
    }

    @Test("A step keeps the last outcome recorded for it")
    func lastOutcomeWins() {
        var progress = OnboardingProgress()
        progress.record(.skipped, for: .profile)
        progress.record(.completed, for: .profile)
        progress.record(.skipped, for: .permission(.location))
        #expect(progress.outcome(of: .profile) == .completed)
        #expect(progress.outcome(of: .permission(.location)) == .skipped)
        #expect(progress.completedCount == 1)
        #expect(progress.skippedCount == 1)
        #expect(progress.hasBegun)
    }

    @Test("Custom steps are told apart by name")
    func customStepsByName() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .custom("theme"))
        #expect(progress.outcome(of: .custom("theme")) == .completed)
        #expect(progress.outcome(of: .custom("terms")) == nil)
    }

    @Test("Saved and read back, it's the same")
    func roundTrip() throws {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.skipped, for: .permission(.contacts))
        progress.record(.completed, for: .custom("theme"))
        progress.markFinished()
        let data = try JSONEncoder().encode(progress)
        #expect(try JSONDecoder().decode(OnboardingProgress.self, from: data) == progress)
    }

    @Test("An outcome a later version wrote is left out, and the rest is kept")
    func unknownOutcomesAreLeftOut() throws {
        let data = Data(#"{"finished":false,"outcomes":{"welcome":"completed","profile":"postponed"}}"#.utf8)
        let progress = try JSONDecoder().decode(OnboardingProgress.self, from: data)
        #expect(progress.outcome(of: .welcome) == .completed)
        #expect(progress.outcome(of: .profile) == nil)
    }

    @Test("Fields a later version added are ignored, and missing ones mean nothing done")
    func lenientFields() throws {
        let later = Data(#"{"finished":true,"outcomes":{},"version":9,"seenAt":12}"#.utf8)
        #expect(try JSONDecoder().decode(OnboardingProgress.self, from: later).isFinished)
        let empty = try JSONDecoder().decode(OnboardingProgress.self, from: Data("{}".utf8))
        #expect(empty == OnboardingProgress())
    }
}
