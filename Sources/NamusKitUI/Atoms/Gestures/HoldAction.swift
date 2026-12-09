import SwiftUI

extension View {
    /// Makes people press and hold this view for `duration` to act, so an action that's hard to undo, such as sending
    /// an alert for help, never happens by a brushed tap; letting go early cancels it.
    ///
    /// While the finger is down, `progress` fills from 0 to 1 over `duration` at an even pace, for a ring such as a
    /// progress view with ``RingProgressViewStyle`` to show how long is left; at 1 the action runs, the theme's impact
    /// haptic plays, and `progress` empties. Let go before then and `progress` empties in the theme's quick motion
    /// without acting; where motion is reduced it eases back. The fill keeps its even pace whatever the motion, since
    /// it says how long is left. The view takes the press over at least ``HitArea/minimumSize``, and a finger that
    /// moves off it cancels the hold. Disabled, as `.disabled(true)` makes it, it doesn't act, and the action isn't
    /// offered.
    ///
    /// ```swift
    /// @State private var held = 0.0
    ///
    /// Label("Send alert", systemImage: "sos")
    ///     .overlay {
    ///         ProgressView(value: held).progressViewStyle(.ring(tone: .danger))
    ///     }
    ///     .holdAction(duration: .seconds(2), progress: $held) { sendAlert() }
    /// ```
    ///
    /// VoiceOver, Voice Control and Full Keyboard Access offer the action by name, "Confirm" unless you give `label`,
    /// among the view's actions: choosing it there is the deliberate step that holding is for touch, so a plain
    /// double tap doesn't act. Name what it does, never the gesture: not "Hold to send". Apply it to a view VoiceOver
    /// reads as one element, and say in its label what holding does. It writes nothing to the log; log the action in
    /// `action`.
    ///
    /// Don't use it for everyday actions, which should take a tap, or to slow people down where nothing is at stake.
    ///
    /// - Parameters:
    ///   - duration: How long people hold before it acts.
    ///   - progress: How far the hold has gone, from 0 to 1, for a view that shows it; nil when nothing does.
    ///   - label: The action's name for assistive technologies; "Confirm", in the kit's languages, when nil.
    ///   - action: What a completed hold, or the named action, does.
    public func holdAction(
        duration: Duration,
        progress: Binding<Double>? = nil,
        label: Text? = nil,
        perform action: @escaping () -> Void
    ) -> some View {
        modifier(HoldActionModifier(duration: duration, progress: progress, label: label, action: action))
    }
}

/// The press, the progress it fills, the haptic when it completes, and the named action.
private struct HoldActionModifier: ViewModifier {
    let duration: Duration
    let progress: Binding<Double>?
    let label: Text?
    let action: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hold = HoldPhase.idle
    @State private var completions = 0

    func body(content: Content) -> some View {
        let element = HoldLook.element(label: label, isEnabled: isEnabled)
        content
            .minimumHitArea(element.hitSide)
            .onLongPressGesture(
                minimumDuration: HoldLook.seconds(duration),
                maximumDistance: HoldLook.maximumDistance
            ) {
                apply(.completed)
            } onPressingChanged: { isPressing in
                apply(isPressing ? .pressed : .released)
            }
            .haptic(.impact, trigger: completions)
            .accessibleElement(element) { _ in action() }
    }

    /// Moves the hold on by `event`, fills or empties `progress` as the new phase says, and acts when it completes.
    private func apply(_ event: HoldPhase.Event) {
        guard isEnabled else { return }
        let step = hold.next(event)
        hold = step.phase
        switch step.progress {
        case .unchanged:
            break
        case .fills:
            withAnimation(.linear(duration: HoldLook.seconds(duration))) { progress?.wrappedValue = 1 }
        case .empties:
            withAnimation(theme.motion.animation(.quick)) { progress?.wrappedValue = 0 }
        }
        if step.acts {
            completions += 1
            action()
        }
    }
}

/// Where a hold has got to, and what each press, release and completion does to it: a value the view keeps while the
/// finger is down, and the tests drive.
enum HoldPhase: Equatable {
    /// Nothing is pressed.
    case idle
    /// The finger is down and the time is running.
    case holding
    /// The hold ran its time and acted; the finger may still be down.
    case completed

    /// What happens to a hold.
    enum Event: Equatable {
        /// The finger went down.
        case pressed
        /// The finger came up, or moved off the view.
        case released
        /// The finger stayed down for the whole duration.
        case completed
    }

    /// What a step does to the progress shown.
    enum ProgressChange: Equatable {
        /// Leaves it as it is.
        case unchanged
        /// Fills it to 1 over the hold's duration.
        case fills
        /// Empties it to 0.
        case empties
    }

    /// One step of a hold: where it goes, what it does to the progress, and whether the action runs.
    struct Step: Equatable {
        /// The phase after the step.
        let phase: HoldPhase
        /// What the step does to the progress shown.
        let progress: ProgressChange
        /// Whether the action runs.
        let acts: Bool
    }

    /// The step `event` takes from this phase. SwiftUI may tell of the release before or after the completion, so a
    /// release while holding empties the progress, and a completion acts once, whichever comes first.
    func next(_ event: Event) -> Step {
        switch (self, event) {
        case (.idle, .pressed), (.completed, .pressed):
            Step(phase: .holding, progress: .fills, acts: false)
        case (.holding, .released):
            Step(phase: .idle, progress: .empties, acts: false)
        case (.holding, .completed), (.idle, .completed):
            Step(phase: .completed, progress: .empties, acts: true)
        case (.completed, .released):
            Step(phase: .idle, progress: .unchanged, acts: false)
        case (.holding, .pressed), (.idle, .released), (.completed, .completed):
            Step(phase: self, progress: .unchanged, acts: false)
        }
    }
}

/// The measures of a hold, and what assistive technologies get from it.
enum HoldLook {
    /// How far the finger may move and still be holding: half the minimum tap area, so a steady finger holds and a
    /// slide away cancels.
    static let maximumDistance = HitArea.minimumSize / 2

    /// `duration` in seconds, never less than 0.
    static func seconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return max(Double(seconds) + Double(attoseconds) / 1e18, 0)
    }

    /// The action offered by name in place of the hold, while the view is enabled; taps over the minimum area.
    static func element(label: Text?, isEnabled: Bool) -> AccessibleElement<SingleAction> {
        AccessibleElement(
            actions: isEnabled ? [.init(name: label ?? confirm, action: .perform)] : [],
            hitSide: HitArea.minimumSize
        )
    }

    /// The action's name when the app gives none.
    static var confirm: Text {
        Text("Confirm", bundle: #bundle, comment: "The name of an action that does what holding a button does.")
    }
}

#Preview("Hold action") {
    ThemesPreview {
        HoldActionPreview()
    }
}

/// A button to hold, with a ring that fills as it's held, in a preview.
private struct HoldActionPreview: View {
    @State private var held = 0.0
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Icon(systemImage: "sos", coloring: .danger, textStyle: .title2)
            .padding(theme.spacing.large)
            .overlay {
                ProgressView(value: held)
                    .progressViewStyle(.ring(tone: .danger))
            }
            .holdAction(duration: .seconds(2), progress: $held) {}
    }
}
