import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// How a count badge moves when the app animates a change of its count: its digits roll to the new count and it grows
/// for a moment, timed by the app's animation; it changes in place for a change set without animation, where motion is
/// reduced, or where `badgeTransition(.none)` says so. The Mac draws no animation off screen, so the choices are
/// checked as the values the badge draws with, and where the kit's sources set them.
struct BadgeTransitionTests {
    @Test(
        "A changing number rolls to the next with the system's numeric transition wherever the theme moves things",
        arguments: [Theme.MotionStyle.calm, .standard, .expressive]
    )
    func rolls(motion: Theme.MotionStyle) {
        #expect(MotionNumberChange.transition(for: 7, motion: motion, rolls: true) == .numericText(value: 7))
        #expect(MotionNumberChange.transition(for: 120, motion: motion, rolls: true) == .numericText(value: 120))
    }

    @Test("Where motion is reduced, or the number is told not to move, it changes in place")
    func changesInPlace() {
        #expect(MotionNumberChange.transition(for: 7, motion: .reduced, rolls: true) == .identity)
        for motion in Theme.MotionStyle.allCases {
            #expect(MotionNumberChange.transition(for: 7, motion: motion, rolls: false) == .identity, "\(motion)")
        }
    }

    @Test(
        "Wherever the theme moves things, a count badge moves: it rolls, and grows by its tokens' scale or the kit's",
        arguments: [Theme.MotionStyle.calm, .standard, .expressive]
    )
    func moves(motion: Theme.MotionStyle) {
        let kits = BadgeCountMotion(tokens: BadgeTokens(), motion: motion, transition: .automatic)
        #expect(kits.moves)
        #expect(kits.growScale == 1.15)
        let tokens = BadgeTokens(changeScale: 1.3)
        #expect(BadgeCountMotion(tokens: tokens, motion: motion, transition: .automatic).growScale == 1.3)
    }

    /// Under Reduce Motion the badge stopped growing, but its own quick ease still widened it from 9 to 10.
    @Test("Where motion is reduced, or it's told not to move, a badge keeps still: it neither rolls nor grows")
    func stillWhereNotMoving() {
        let tokens = BadgeTokens(changeScale: 1.3)
        let reduced = BadgeCountMotion(tokens: tokens, motion: .reduced, transition: .automatic)
        #expect(!reduced.moves)
        #expect(reduced.growScale == 1)
        for motion in Theme.MotionStyle.allCases {
            let told = BadgeCountMotion(tokens: tokens, motion: motion, transition: .none)
            #expect(!told.moves, "\(motion)")
            #expect(told.growScale == 1, "\(motion)")
        }
    }

    @Test("A scale below 1, or one that isn't a number, never shrinks the badge", arguments: [0.5, 0, -2, .nan])
    func neverShrinks(scale: CGFloat) {
        let tokens = BadgeTokens(changeScale: scale)
        #expect(BadgeCountMotion(tokens: tokens, motion: .standard, transition: .automatic).growScale == 1)
    }

    @Test("A moving badge's count keeps the app's animation; a still one's change lands at once, even when animated")
    func timesTheChange() {
        let moving = BadgeCountMotion(tokens: BadgeTokens(), motion: .standard, transition: .automatic)
        var animated = Transaction(animation: .easeIn(duration: 0.3))
        moving.time(&animated)
        #expect(animated.animation == .easeIn(duration: 0.3), "the app's own animation times it")
        var plain = Transaction()
        moving.time(&plain)
        #expect(plain.animation == nil, "a change set without animation stays without one")
        let reduced = BadgeCountMotion(tokens: BadgeTokens(), motion: .reduced, transition: .automatic)
        let told = BadgeCountMotion(tokens: BadgeTokens(), motion: .expressive, transition: .none)
        for still in [reduced, told] {
            var transaction = Transaction(animation: .easeIn(duration: 0.3))
            still.time(&transaction)
            #expect(transaction.animation == nil, "not even its width eases")
        }
    }

    /// The grow ran on every change of the count, animated or not, in the badge's own timing.
    @Test("The grow follows the app's animation: none at rest, most halfway through a change by one")
    func growsWithTheChange() {
        var rising = BadgeGrowEffect(count: 4, peak: 1.2)
        #expect(rising.scale == 1, "at rest, as a change set without animation lands")
        let steps: [(position: Double, scale: CGFloat)] = [(3, 1), (3.25, 1.15), (3.5, 1.2), (3.75, 1.15), (4, 1)]
        for step in steps {
            rising.animatableData = step.position
            #expect(abs(rising.scale - step.scale) < 0.000_001, "from 3 to 4, at \(step.position)")
        }
        var down = BadgeGrowEffect(count: 3, peak: 1.2)
        down.animatableData = 3.5
        #expect(abs(down.scale - 1.2) < 0.000_001, "down from 4 to 3 alike")
        var jump = BadgeGrowEffect(count: 12, peak: 1.2)
        jump.animatableData = 5
        #expect(jump.scale == 1, "a larger change grows only as it arrives")
        jump.animatableData = 11.5
        #expect(abs(jump.scale - 1.2) < 0.000_001)
    }

    @Test("The badge grows about its centre, so it drifts in neither direction")
    func growsAboutItsCentre() {
        var effect = BadgeGrowEffect(count: 4, peak: 1.2)
        effect.animatableData = 3.5
        let transform = effect.effectValue(size: CGSize(width: 20, height: 18))
        #expect(abs(transform.m11 - 1.2) < 0.000_001 && abs(transform.m22 - 1.2) < 0.000_001)
        let centre = CGPoint(x: 10, y: 9).applying(CGAffineTransform(
            a: transform.m11, b: transform.m12, c: transform.m21, d: transform.m22, tx: transform.m31, ty: transform.m32
        ))
        #expect(abs(centre.x - 10) < 0.000_001 && abs(centre.y - 9) < 0.000_001)
    }

    @Test("A nearer layer's badge tokens win, value by value, and leave the rest to the layer below")
    func overridden() {
        let below = BadgeTokens(changeScale: 1.3)
        #expect(below.overridden(by: BadgeTokens()) == below)
        #expect(below.overridden(by: BadgeTokens(changeScale: 1.1)) == BadgeTokens(changeScale: 1.1))
    }

    @Test("The theme's components carry the badge's tokens, named for the overrides' log")
    func registered() {
        var overrides = Theme.Components()
        overrides.badge = BadgeTokens(changeScale: 1.2)
        #expect(overrides.overriddenNames.contains("badge"))
        #expect(Theme.Components().overridden(by: overrides).badge == BadgeTokens(changeScale: 1.2))
    }

    @Test("Badges move by default, and badgeTransition(.none) keeps the badges under it still")
    @MainActor
    func environment() {
        #expect(BadgeTransitionRecorder.read { $0 } == .automatic)
        #expect(BadgeTransitionRecorder.read { $0.badgeTransition(.none) } == BadgeTransition.none)
        let nearest = BadgeTransitionRecorder.read { $0.badgeTransition(.automatic).badgeTransition(.none) }
        #expect(nearest == .automatic, "the setting nearest the badge wins")
    }

    /// Badge set its own content transition nowhere, but its count changed without the theme's numeric transition.
    @Test("A badge changes its count through the theme's motion, and sets no content transition of its own")
    func changesThroughTheOwner() throws {
        let path = "Molecules/Badge.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        #expect(KitSources.code(of: file.text).contains(".motionNumberChange("))
        #expect(try ContentTransitionSources.ownContentTransitions().contains { $0.path == path } == false)
    }

    /// The badge animated its own count, so every count badge rolled and grew whether or not the app animated the
    /// change: a sync that raised ten threads' unread counts moved ten badges at once.
    @Test("A badge adds no animation of its own: only a change the app animates moves it, through its count motion")
    func timedByTheApp() throws {
        let path = "Molecules/Badge.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let code = KitSources.code(of: file.text)
        for own in [".animation(", ".phaseAnimator(", ".keyframeAnimator(", "withAnimation"] {
            #expect(!code.contains(own), "the badge times its count with \(own)")
        }
        #expect(code.contains("BadgeCountMotion("), "one value decides how the count moves")
        #expect(code.contains("BadgeGrowEffect("), "the grow follows the app's animation")
        #expect(code.contains(".transaction(value:"), "a still badge takes the app's animation off its count")
    }

    @Test("VoiceOver hears the count a moving badge shows, as a still one's, and nothing announced of its own")
    @MainActor
    func readingUnchanged() {
        let moving = Badge(count: 7)
        #expect(moving.accessibility == ViewAccessibility())
        #expect(!moving.accessibility.traits.contains(.updatesFrequently))
        #expect(Badge(count: 1_000).accessibility.englishLabel == "More than 99")
        let drawn = AppliedAccessibilityReading.values(in: Badge(count: 7).badgeTransition(.none))
        #expect(drawn == [ViewAccessibility()])
    }
}

/// Reads the badge transition a badge would read, under the modifiers a test applies around it.
@MainActor
private enum BadgeTransitionRecorder {
    /// The transition a view reads under `modifiers`, applied around it as an app applies them around a badge.
    static func read(_ modifiers: (Probe) -> some View) -> BadgeTransition? {
        let box = Box()
        let renderer = ImageRenderer(content: modifiers(Probe(box: box)))
        _ = renderer.cgImage
        return box.transition
    }

    final class Box {
        var transition: BadgeTransition?
    }

    /// A view in a badge's place, which keeps the transition it reads.
    struct Probe: View {
        let box: Box
        @Environment(\.badgeTransition) private var transition

        var body: some View {
            Color.clear
                .frame(width: 1, height: 1)
                .onAppear { box.transition = transition }
        }
    }
}
