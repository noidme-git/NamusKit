import SwiftUI
import Testing
@testable import NamusKitUI

/// How a count badge moves when its count changes: its digits roll to the new count and it grows for a moment, in the
/// theme's motion; it changes in place where motion is reduced, or where `badgeTransition(.none)` says so. The Mac
/// draws no animation off screen, so the choices are checked as the values the badge draws with, and where the kit's
/// sources set them.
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

    @Test("A count badge grows for a moment by its tokens' scale, the kit's own where they give none")
    func grows() {
        #expect(BadgeMetrics.changeScale(BadgeTokens(), motion: .standard, transition: .automatic) == 1.15)
        let tokens = BadgeTokens(changeScale: 1.3)
        for motion in [Theme.MotionStyle.calm, .standard, .expressive] {
            #expect(BadgeMetrics.changeScale(tokens, motion: motion, transition: .automatic) == 1.3, "\(motion)")
        }
    }

    @Test("A badge doesn't grow where motion is reduced, or where it's told not to move")
    func stillWhereNotMoving() {
        let tokens = BadgeTokens(changeScale: 1.3)
        #expect(BadgeMetrics.changeScale(tokens, motion: .reduced, transition: .automatic) == 1)
        for motion in Theme.MotionStyle.allCases {
            #expect(BadgeMetrics.changeScale(tokens, motion: motion, transition: .none) == 1, "\(motion)")
        }
    }

    @Test("A scale below 1, or one that isn't a number, never shrinks the badge", arguments: [0.5, 0, -2, .nan])
    func neverShrinks(scale: CGFloat) {
        let tokens = BadgeTokens(changeScale: scale)
        #expect(BadgeMetrics.changeScale(tokens, motion: .standard, transition: .automatic) == 1)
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
