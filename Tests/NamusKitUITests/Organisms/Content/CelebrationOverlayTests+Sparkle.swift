import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The short sparkle a celebration can burst with as it shows: once, in under a second, in the theme's motion, behind
/// the faces; never with Reduce Motion, where the words fade in alone; and never heard by VoiceOver.
@MainActor
struct CelebrationSparkleTests {
    typealias Look = CelebrationOverlayLook

    /// The overlay with its faces and one action, sparkling where `sparkles`.
    static func overlay(sparkles: Bool) -> some View {
        CelebrationOverlay(
            CelebrationOverlayTests.title,
            message: CelebrationOverlayTests.message,
            people: CelebrationOverlayTests.people,
            sparkles: sparkles,
            primary: BarAction(String("Send a message")) {}
        )
        .frame(width: 360, height: 560)
    }

    @Test(
        "It plays once, as the theme's emphasized change, settled in under a second, and is gone once it has",
        arguments: [Theme.MotionStyle.calm, .standard, .expressive]
    )
    func once(motion: Theme.MotionStyle) {
        #expect(Look.playsSparkle(true, motion: motion))
        #expect(Look.sparkleAnimation(motion) == motion.animation(.emphasized))
        #expect(motion.duration(.emphasized) < 1, "\(motion): under a second")
        #expect(Look.sparkleOpacity(hasBurst: false) == 1, "it shows as the overlay does")
        #expect(Look.sparkleOpacity(hasBurst: true) == 0, "once it has burst it's gone, so it never plays again")
        #expect(Look.sparkleScale(hasBurst: true) > Look.sparkleScale(hasBurst: false), "it bursts outward")
    }

    @Test("With Reduce Motion, or a theme without decorative motion, it doesn't play; nor where the app didn't ask")
    func reduced() {
        #expect(!Look.playsSparkle(true, motion: .reduced))
        #expect(!Look.playsSparkle(true, motion: Theme.highContrast.motion), "high contrast moves nothing for show")
        #expect(!Look.playsSparkle(false, motion: .standard))
        let reduced = ResolvedTheme(
            theme: Theme.Family.solid.theme,
            settings: AccessibilityPreferences(reducesMotion: true)
        )
        #expect(!Look.playsSparkle(true, motion: reduced.motion), "Reduce Motion wins over every theme")
    }

    @Test(
        "It draws behind the faces as it shows; with Reduce Motion, or a theme moving nothing for show, it doesn't",
        arguments: Theme.Family.allCases
    )
    func drawn(family: Theme.Family) throws {
        func draw(_ view: some View) throws -> Pixels {
            try ComponentDirection.draw(view, in: family, direction: .leftToRight)
        }
        let plain = try draw(Self.overlay(sparkles: false))
        let sparkling = try draw(Self.overlay(sparkles: true))
        if Look.playsSparkle(true, motion: family.theme.motion) {
            #expect(!sparkling.matches(plain), "\(family): the sparkle shows")
        } else {
            #expect(sparkling.matches(plain), "\(family): a theme without decorative motion shows the words alone")
        }
        let reduced = try draw(Self.overlay(sparkles: false).forcingAccessibility(.reducesMotion))
        let reducedSparkle = try draw(Self.overlay(sparkles: true).forcingAccessibility(.reducesMotion))
        #expect(reducedSparkle.matches(reduced), "\(family): the words alone")
    }

    @Test("VoiceOver hears the overlay as it does without the sparkle: the visual is hidden, the words read once")
    func hidden() {
        let sparkling = AppliedAccessibilityReading.values(in: Self.overlay(sparkles: true))
        let plain = AppliedAccessibilityReading.values(in: Self.overlay(sparkles: false))
        #expect(Look.sparkleAccessibility == .hidden)
        #expect(sparkling.contains(Look.sparkleAccessibility), "the sparkle is hidden")
        let hidden = Look.sparkleAccessibility
        #expect(sparkling.filter { $0 != hidden } == plain.filter { $0 != hidden }, "the rest reads as it did")
        #expect(sparkling.filter { $0 == Look.titleAccessibility(CelebrationOverlayTests.title) }.count == 1)
    }

    @Test("Its sample sparkles over a stand-in for the other person's photo")
    func sample() throws {
        let pixels = try ComponentDirection.draw(
            ProfileSampleView(sample: .celebrationOverlaySparkle),
            in: .solid,
            direction: .leftToRight
        )
        #expect(pixels.hasVisiblePixels)
        #expect(ProfileSample.allCases.contains(.celebrationOverlaySparkle))
    }
}
