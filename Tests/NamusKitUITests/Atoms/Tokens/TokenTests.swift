import SwiftUI
import Testing
@testable import NamusKitUI

struct SpacingTests {
    @Test("The regular scale runs from 2 to 48 points")
    func values() {
        let spacing = Theme.Density.regular.spacing
        #expect(spacing.steps == [2, 4, 8, 12, 16, 24, 32, 48])
        #expect(spacing == Spacing.standard)
        #expect(spacing.xxSmall == 2)
        #expect(spacing.medium == 12)
        #expect(spacing.xxxLarge == 48)
    }

    @Test("Each step is larger than the last, at every density", arguments: Theme.Density.allCases)
    func increasing(density: Theme.Density) {
        let steps = density.spacing.steps
        for (smaller, larger) in zip(steps, steps.dropFirst()) {
            #expect(smaller < larger, "\(density): \(steps)")
        }
    }

    @Test("Every regular step from 4 up is on the 4-point grid")
    func onTheGrid() {
        for value in Spacing.standard.steps.dropFirst() {
            #expect(value.truncatingRemainder(dividingBy: 4) == 0, "\(value)")
        }
    }

    @Test("Every step at every density is on the 2-point grid", arguments: Theme.Density.allCases)
    func onTheHalfGrid(density: Theme.Density) {
        for value in density.spacing.steps {
            #expect(value.truncatingRemainder(dividingBy: 2) == 0 && value >= 2, "\(density): \(value)")
        }
    }

    @Test("Compact is tighter and comfortable looser than regular, step by step")
    func densitiesOrder() {
        let compact = Theme.Density.compact.spacing.steps
        let regular = Theme.Density.regular.spacing.steps
        let comfortable = Theme.Density.comfortable.spacing.steps
        for index in regular.indices {
            #expect(compact[index] <= regular[index] && regular[index] <= comfortable[index], "step \(index)")
        }
        #expect(compact != regular && comfortable != regular)
    }

    @Test("A theme's spacing is its density's")
    func themeSpacing() {
        #expect(Theme.glass.spacing == Theme.Density.regular.spacing)
        #expect(Theme.outlined.spacing == Theme.Density.comfortable.spacing)
    }
}

struct CornersTests {
    @Test("Rounded corners are Apple's usual radii, and every preset grows from small to extra large")
    func values() {
        #expect(Theme.Corners.rounded.scale == [8, 12, 20, 28])
        for corners in [Theme.Corners.sharp, .rounded, .round] {
            #expect(corners.scale == corners.scale.sorted() && Set(corners.scale).count == 4)
        }
        #expect(Theme.Corners.sharp.large < Theme.Corners.rounded.large)
        #expect(Theme.Corners.rounded.large < Theme.Corners.round.large)
    }

    @Test("Each role takes its shape from the corners", arguments: SurfaceRole.allCases)
    func roleShapes(role: SurfaceRole) {
        let rounded = Theme.Corners.rounded
        let expected: SurfaceShape = switch role {
        case .background: .rectangle
        case .card, .menu: .roundedRectangle(radius: rounded.large)
        case .field, .outgoingBubble, .incomingBubble: .roundedRectangle(radius: rounded.medium)
        case .sheet: .roundedRectangle(radius: rounded.extraLarge)
        case .chip, .bar, .floatingControl, .overlayOnMedia: .capsule
        }
        #expect(rounded.shape(for: role) == expected)
    }

    @Test("Without capsule controls, chips take the small radius and floating controls the medium one")
    func roundedRectangleControls() {
        let sharp = Theme.Corners.sharp
        #expect(sharp.shape(for: .chip) == .roundedRectangle(radius: sharp.small))
        #expect(sharp.shape(for: .floatingControl) == .roundedRectangle(radius: sharp.medium))
        #expect(sharp.smallControl == .roundedRectangle(radius: sharp.small))
    }

    @Test("A circle is centred and as wide as the shorter side")
    func circle() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 40)
        #expect(SurfaceShape.circle.path(in: rect).boundingRect == CGRect(x: 30, y: 0, width: 40, height: 40))
        let inset = SurfaceShape.circle.inset(by: 2).path(in: rect).boundingRect
        #expect(inset == CGRect(x: 32, y: 2, width: 36, height: 36))
    }

    @Test("A rounded surface shape inset for a border keeps its corners concentric")
    func insetShape() {
        let shape = SurfaceShape.roundedRectangle(radius: 12).inset(by: 2)
        let rect = CGRect(x: 0, y: 0, width: 100, height: 40)
        #expect(shape.path(in: rect).boundingRect == rect.insetBy(dx: 2, dy: 2))
    }
}

struct HitAreaTests {
    @Test("The minimum is Apple's default for the platform")
    func minimum() {
        #if os(macOS)
        #expect(HitArea.minimumSize == 28)
        #else
        #expect(HitArea.minimumSize == 44)
        #endif
    }

    @Test("A small view's area grows about its centre", arguments: [
        (CGRect(x: 10, y: 10, width: 20, height: 20), CGRect(x: -2, y: -2, width: 44, height: 44)),
        (CGRect(x: 0, y: 0, width: 100, height: 30), CGRect(x: 0, y: -7, width: 100, height: 44)),
        (CGRect(x: 0, y: 0, width: 30, height: 100), CGRect(x: -7, y: 0, width: 44, height: 100))
    ] as [(CGRect, CGRect)])
    func grows(rect: CGRect, area: CGRect) {
        #expect(HitArea.area(around: rect, minimum: 44) == area)
    }

    @Test("A view already large enough keeps its own area")
    func keepsLargeViews() {
        let rect = CGRect(x: 5, y: 5, width: 60, height: 50)
        #expect(HitArea.area(around: rect, minimum: 44) == rect)
    }

    @Test("The hit area's shape is that area")
    func shape() {
        let path = MinimumHitAreaShape(minimum: 44).path(in: CGRect(x: 0, y: 0, width: 24, height: 24))
        #expect(path.boundingRect == CGRect(x: -10, y: -10, width: 44, height: 44))
    }
}

struct MotionTests {
    @Test("Reduce Motion turns every style into the reduced one", arguments: Theme.MotionStyle.allCases)
    func reducedBySetting(style: Theme.MotionStyle) {
        #expect(style.resolved(for: AccessibilityPreferences(reducesMotion: true)) == .reduced)
        #expect(style.resolved(for: .standard) == style)
    }

    @Test("Reduced motion is one short ease for every kind of change", arguments: Motion.allCases)
    func reducedIsOneEase(motion: Motion) {
        #expect(Theme.MotionStyle.reduced.animation(motion) == .easeInOut(duration: 0.15))
    }

    /// An ease only retimes a change; a view that comes and goes must stop moving, so it fades instead.
    @Test("Only reduced motion fades views that come and go, and keeps pressed controls still")
    func transitions() {
        for style in Theme.MotionStyle.allCases {
            #expect(style.fadesTransitions == (style == .reduced), "\(style)")
            #expect(style.settlesPressedControls == (style != .reduced), "\(style)")
        }
    }

    @Test("Within each style, each kind of change has its own animation", arguments: [
        Theme.MotionStyle.calm, .standard, .expressive
    ])
    func distinct(style: Theme.MotionStyle) {
        #expect(style.animation(.standard) != style.animation(.quick))
        #expect(style.animation(.standard) != style.animation(.emphasized))
        #expect(style.animation(.quick) != style.animation(.emphasized))
    }

    @Test("The standard style keeps the kit's springs, and the styles differ from each other")
    func styles() {
        #expect(Theme.MotionStyle.standard.animation(.standard) == .spring(duration: 0.35, bounce: 0))
        #expect(Theme.MotionStyle.standard.animation(.emphasized) == .spring(duration: 0.5, bounce: 0.15))
        #expect(Theme.MotionStyle.calm.animation(.emphasized) != Theme.MotionStyle.standard.animation(.emphasized))
        #expect(Theme.MotionStyle.expressive.animation(.standard) != Theme.MotionStyle.standard.animation(.standard))
    }

    @Test("Reduced motion doesn't pulse; livelier motion pulses quicker, to the theme's pulse floor")
    func pulses() throws {
        #expect(Theme.MotionStyle.reduced.pulsePeriod == nil)
        let calm = try #require(Theme.MotionStyle.calm.pulsePeriod)
        let standard = try #require(Theme.MotionStyle.standard.pulsePeriod)
        let expressive = try #require(Theme.MotionStyle.expressive.pulsePeriod)
        #expect(calm > standard && standard > expressive)
        for motion in [Theme.MotionStyle.calm, .standard, .expressive] {
            let theme = ResolvedTheme(theme: Theme(motion: motion), settings: .standard)
            let pulse = try #require(theme.pulse)
            #expect(pulse.period == motion.pulsePeriod)
            #expect(pulse.minimumOpacity == Theme.Opacities.standard.pulseFloor)
        }
        let reduced = ResolvedTheme(theme: .glass, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(reduced.pulse == nil)
    }

    @Test("What the clock moves is drawn at most 30 times a second, below the display's full rate")
    func clockFrames() {
        #expect(Theme.MotionStyle.frameInterval >= 1.0 / 30)
    }
}

struct PulseTests {
    let pulse = Theme.MotionStyle.Pulse(period: 1.6, minimumOpacity: 0.45)

    @Test("A pulse starts opaque, fades to its lowest halfway and comes back, the same in every pulse")
    func opacity() {
        let start = Date(timeIntervalSinceReferenceDate: 16)
        #expect(abs(pulse.opacity(at: start) - 1) < 1e-9)
        let halfway = start.addingTimeInterval(pulse.period / 2)
        #expect(abs(pulse.opacity(at: halfway) - pulse.minimumOpacity) < 1e-9)
        let quarter = pulse.opacity(at: start.addingTimeInterval(pulse.period / 4))
        #expect(quarter > pulse.minimumOpacity && quarter < 1)
        let nextPulse = pulse.opacity(at: start.addingTimeInterval(pulse.period * 5 + pulse.period / 4))
        #expect(abs(nextPulse - quarter) < 1e-9)
    }

    @Test("Opacity stays between the lowest and fully opaque, at any time, even before the reference date")
    func bounds() {
        let pulse = Theme.MotionStyle.Pulse(period: 1.2, minimumOpacity: 0.45)
        for seconds in stride(from: -10.0, through: 10.0, by: 0.37) {
            let opacity = pulse.opacity(at: Date(timeIntervalSinceReferenceDate: seconds))
            #expect(opacity >= pulse.minimumOpacity - 1e-9 && opacity <= 1 + 1e-9, "\(seconds)")
        }
    }

    @Test("A period of zero or less doesn't pulse")
    func emptyPeriod() {
        let date = Date(timeIntervalSinceReferenceDate: 3)
        #expect(Theme.MotionStyle.Pulse(period: 0, minimumOpacity: 0.45).opacity(at: date) == 1)
        #expect(Theme.MotionStyle.Pulse(period: -1, minimumOpacity: 0.45).opacity(at: date) == 1)
    }
}
