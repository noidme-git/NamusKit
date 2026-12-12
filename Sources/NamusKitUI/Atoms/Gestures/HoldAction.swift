import SwiftUI

extension View {
    /// Makes people press and hold this view for `duration` to act, so an action that's hard to undo, such as sending
    /// an alert for help, never happens by a brushed tap; letting go early cancels it.
    ///
    /// While the finger is down, `progress` follows the time held on the view's clock, from 0 as the finger goes down
    /// to 1 after `duration`, at an even pace, for a ring such as a progress view with ``RingProgressViewStyle`` to
    /// show how long is left. It's set as often as the theme's clock-driven views are drawn, each time in a short
    /// linear animation to the next value, so a ring fills smoothly between. At 1 the action runs, the theme's impact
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
    ///     .holdAction(duration: .seconds(2), progress: $held, label: "Send alert") { source in
    ///         log.info("alert sent source=\(public: source)")
    ///         sendAlert()
    ///     }
    /// ```
    ///
    /// VoiceOver, Voice Control and Full Keyboard Access offer the action by name, `label`, among the view's actions:
    /// choosing it there is the deliberate step that holding is for touch, so a plain double tap doesn't act. VoiceOver
    /// already says a view has actions; its hint, "Choose it from the actions; a double tap does nothing", says the
    /// rest. With Voice Control, people say "Show actions" and then the action's name, as for any view with actions;
    /// saying "Tap" and the view's label does nothing, so name the view for what it does.
    /// Choosing it runs the action at once, as completing the hold does; it shows no confirmation of its own. Where an
    /// action must be confirmed in words first, that's the job of the control built on this modifier, such as a
    /// hold-to-confirm button, which asks before it acts. Name what it does, never the gesture: not "Hold to send", and
    /// never a word that could name any action, such as "Confirm". Apply it to a view VoiceOver reads as one element,
    /// and say in its label what holding does. It writes nothing to the log; `action` is told whether the hold or the
    /// named action asked for it, so log the action and where it came from there.
    ///
    /// Don't use it for everyday actions, which should take a tap, or to slow people down where nothing is at stake.
    ///
    /// - Made of: a long press that reports its pressing, the view's clock, and the theme's impact haptic.
    /// - Used by: ``HoldToConfirmButton``, beside a progress view with ``RingProgressViewStyle``, and an app's actions
    ///   that are hard to undo, such as an alert for help.
    ///
    /// - Parameters:
    ///   - duration: How long people hold before it acts.
    ///   - progress: How far the hold has gone, from 0 to 1, for a view that shows it; nil when nothing does.
    ///   - label: The action's name for assistive technologies: what holding does, such as "Send alert".
    ///   - action: What a completed hold, or the named action, does, told which of them it was.
    public func holdAction(
        duration: Duration,
        progress: Binding<Double>? = nil,
        label: Text,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        holdAction(
            duration: duration,
            progress: progress,
            label: label,
            accessibility: .namedAction,
            perform: action
        )
    }

    /// Makes people press and hold this view for `duration` to act, with what assistive technologies get from it
    /// decided by `accessibility`: the named action, or nothing beyond the tap area where the control built on it
    /// gives them its own way in, as a hold-to-confirm button asks before it acts. `report` hears each hold begin and
    /// each one let go early, for the control's log.
    func holdAction(
        duration: Duration,
        progress: Binding<Double>?,
        label: Text,
        accessibility: HoldAccessibility,
        report: ((HoldReport) -> Void)? = nil,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        modifier(
            HoldActionModifier(
                duration: duration,
                progress: progress,
                label: label,
                accessibility: accessibility,
                report: report,
                action: action
            )
        )
    }

    /// Makes people press and hold this view for `duration` to act, with the action named by a localized string from
    /// the app's main bundle.
    ///
    /// - Parameters:
    ///   - duration: How long people hold before it acts.
    ///   - progress: How far the hold has gone, from 0 to 1, for a view that shows it; nil when nothing does.
    ///   - labelKey: The action's name for assistive technologies.
    ///   - action: What a completed hold, or the named action, does, told which of them it was.
    public func holdAction(
        duration: Duration,
        progress: Binding<Double>? = nil,
        label labelKey: LocalizedStringKey,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        holdAction(duration: duration, progress: progress, label: Text(labelKey), perform: action)
    }

    /// Makes people press and hold this view for `duration` to act, with the action named by a localized string
    /// resource, such as one from a package's own bundle.
    ///
    /// - Parameters:
    ///   - duration: How long people hold before it acts.
    ///   - progress: How far the hold has gone, from 0 to 1, for a view that shows it; nil when nothing does.
    ///   - labelResource: The action's name for assistive technologies.
    ///   - action: What a completed hold, or the named action, does, told which of them it was.
    @_disfavoredOverload
    public func holdAction(
        duration: Duration,
        progress: Binding<Double>? = nil,
        label labelResource: LocalizedStringResource,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        holdAction(duration: duration, progress: progress, label: Text(labelResource), perform: action)
    }

    /// Makes people press and hold this view for `duration` to act, with the action named by a string shown as it is.
    ///
    /// - Parameters:
    ///   - duration: How long people hold before it acts.
    ///   - progress: How far the hold has gone, from 0 to 1, for a view that shows it; nil when nothing does.
    ///   - label: The action's name for assistive technologies.
    ///   - action: What a completed hold, or the named action, does, told which of them it was.
    @_disfavoredOverload
    public func holdAction<Label: StringProtocol>(
        duration: Duration,
        progress: Binding<Double>? = nil,
        label: Label,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        holdAction(duration: duration, progress: progress, label: Text(label), perform: action)
    }
}

/// What a hold gives assistive technologies in place of the press.
enum HoldAccessibility: Hashable, Sendable {
    /// The action, offered by its name, which runs at once when chosen: the public modifier's way.
    case namedAction
    /// Nothing but the tap area: the control built on the hold gives VoiceOver, Voice Control and the keyboard their
    /// own way in, such as a hold-to-confirm button that asks before it acts.
    case ownedByControl
}

/// The press, the progress it reports from the view's clock, the haptic when it completes, and the named action.
private struct HoldActionModifier: ViewModifier {
    let duration: Duration
    let progress: Binding<Double>?
    let label: Text
    let accessibility: HoldAccessibility
    let report: ((HoldReport) -> Void)?
    let action: (ActionSource) -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hold = HoldPhase.idle
    @State private var completions = 0

    func body(content: Content) -> some View {
        let clock = AnimationTimelineSchedule(
            minimumInterval: Theme.MotionStyle.frameInterval,
            paused: progress == nil || !hold.isHolding
        )
        content
            .viewAccessibility(
                HoldLook.accessibility(label: label, isEnabled: isEnabled, offering: accessibility),
                perform: action
            )
            .onLongPressGesture(
                minimumDuration: HoldLook.seconds(duration),
                maximumDistance: HoldLook.maximumDistance
            ) {
                apply(.completed)
            } onPressingChanged: { isPressing in
                apply(isPressing ? .pressed(.now) : .released(.now))
            }
            .background {
                // The view's clock: it ticks only while a hold that shows its progress is under way.
                TimelineView(clock) { context in
                    Color.clear
                        .onChange(of: context.date) { _, date in
                            show(hold.progress(at: date, duration: HoldLook.seconds(duration)))
                        }
                }
                .allowsHitTesting(false)
            }
            .haptic(.impact, trigger: completions)
    }

    /// Sets `progress` to `shown`, moving to it at the hold's even pace; nothing once the hold has ended.
    private func show(_ shown: Double?) {
        guard let shown else { return }
        withAnimation(HoldLook.fillAnimation) { progress?.wrappedValue = shown }
    }

    /// Moves the hold on by `event`, empties `progress` where the new phase says, and acts when it completes.
    private func apply(_ event: HoldPhase.Event) {
        guard isEnabled else { return }
        let step = hold.next(event, duration: HoldLook.seconds(duration))
        hold = step.phase
        if let told = step.report {
            report?(told)
        }
        if step.empties {
            withAnimation(theme.motion.animation(.quick)) { progress?.wrappedValue = 0 }
        }
        if step.acts {
            completions += 1
            action(.gesture)
        }
    }
}

/// What a hold tells the control built on it, for the control's log: a hold began, or one was let go early, with how
/// far it had got.
enum HoldReport: Equatable {
    /// The finger went down, and the time started.
    case began
    /// The finger came up, or moved off, before the time ran: `progress`, from 0 to 1, is how far it had got.
    case letGo(progress: Double)
}

/// Where a hold has got to, when the finger went down, and what each press, release and completion does to it: a
/// value the view keeps while the finger is down, and the tests drive.
enum HoldPhase: Equatable {
    /// Nothing is pressed.
    case idle
    /// The finger went down at `since`, and the time is running.
    case holding(since: Date)
    /// The hold ran its time and acted; the finger may still be down.
    case completed

    /// What happens to a hold.
    enum Event: Equatable {
        /// The finger went down, at the time it holds.
        case pressed(Date)
        /// The finger came up, or moved off the view, at the time it holds.
        case released(Date)
        /// The finger stayed down for the whole duration.
        case completed
    }

    /// One step of a hold: where it goes, whether the progress shown empties, whether the action runs, and what it
    /// tells the control built on the hold.
    struct Step: Equatable {
        /// The phase after the step.
        let phase: HoldPhase
        /// Whether the progress shown empties to 0.
        let empties: Bool
        /// Whether the action runs.
        let acts: Bool
        /// What the control built on the hold hears of the step, if anything.
        var report: HoldReport?
    }

    /// Whether the finger is down and the time is running.
    var isHolding: Bool {
        if case .holding = self { true } else { false }
    }

    /// The step `event` takes from this phase, for a hold of `duration` seconds. SwiftUI may tell of the release
    /// before or after the completion, so a release while holding empties the progress, and a completion acts once,
    /// whichever comes first; a release after the whole duration is that completion's, not a hold let go early. A
    /// press while holding keeps the time the finger first went down.
    func next(_ event: Event, duration: TimeInterval) -> Step {
        switch (self, event) {
        case (.idle, .pressed(let start)), (.completed, .pressed(let start)):
            Step(phase: .holding(since: start), empties: false, acts: false, report: .began)
        case (.holding(let start), .released(let end)):
            Step(
                phase: .idle,
                empties: true,
                acts: false,
                report: Self.release(after: end.timeIntervalSince(start), of: duration)
            )
        case (.holding, .completed), (.idle, .completed):
            Step(phase: .completed, empties: true, acts: true)
        case (.completed, .released):
            Step(phase: .idle, empties: false, acts: false)
        case (.holding, .pressed), (.idle, .released), (.completed, .completed):
            Step(phase: self, empties: false, acts: false)
        }
    }

    /// How far short of the whole duration a release may come and still be the completion's, in seconds: one frame of
    /// the view's clock. The time held runs from when SwiftUI tells of the press, which can come a little after the
    /// finger went down, while the gesture times the hold from the touch itself, so a hold that ran its time can
    /// measure a few milliseconds short. A finger lifted within this of the end writes no hold let go early.
    static let releaseTolerance = Theme.MotionStyle.frameInterval

    /// What a release `elapsed` seconds into a hold of `duration` seconds tells: a hold let go early, with how far it
    /// got; nothing once the whole duration has run, or all but ``releaseTolerance`` of it, since the completion is on
    /// its way.
    static func release(after elapsed: TimeInterval, of duration: TimeInterval) -> HoldReport? {
        guard elapsed + releaseTolerance < duration else { return nil }
        return .letGo(progress: Self.progress(elapsed: elapsed, duration: duration))
    }

    /// How far the hold has gone at `date`, for a hold of `duration` seconds, while the finger is down; nil otherwise.
    func progress(at date: Date, duration: TimeInterval) -> Double? {
        guard case .holding(let start) = self else { return nil }
        return Self.progress(elapsed: date.timeIntervalSince(start), duration: duration)
    }

    /// How far a hold of `duration` seconds has gone after `elapsed` seconds: at an even pace from 0 to 1, and kept
    /// within them; a hold of no time is whole at once.
    static func progress(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        return min(max(elapsed / duration, 0), 1)
    }
}

/// The measures of a hold, and what assistive technologies get from it.
enum HoldLook {
    /// How far the finger may move and still be holding: half the minimum tap area, so a steady finger holds and a
    /// slide away cancels.
    static let maximumDistance = HitArea.minimumSize / 2

    /// How the progress moves from one tick of the view's clock to the next: linearly, over one frame interval, so a
    /// ring drawn from it fills at the hold's even pace between ticks rather than easing at each. It's the same where
    /// motion is reduced: it says how long is left, as a progress view does, and isn't decoration.
    static let fillAnimation = Animation.linear(duration: Theme.MotionStyle.frameInterval)

    /// `duration` in seconds, never less than 0.
    static func seconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return max(Double(seconds) + Double(attoseconds) / 1e18, 0)
    }

    /// The action offered by name, `label`, in place of the hold, while the view is enabled, which tells the action
    /// it came from there, with a hint that says to choose it there; the view keeps its own label, and takes taps
    /// over the minimum area. Activating the view, as a double tap does, isn't the action: choosing it by name is the
    /// deliberate step, and it runs at once, with no confirmation of its own.
    ///
    /// Where the control built on the hold gives assistive technologies its own way in (`offering` is
    /// ``HoldAccessibility/ownedByControl``), the view only takes taps over the minimum area, and the control says the
    /// rest.
    static func accessibility(
        label: Text,
        isEnabled: Bool,
        offering: HoldAccessibility = .namedAction
    ) -> ViewAccessibility {
        guard offering == .namedAction else {
            return ViewAccessibility(minimumHitSide: HitArea.minimumSize)
        }
        return ViewAccessibility(
            hint: isEnabled ? .kit(chooseFromActions) : nil,
            actions: isEnabled ? [.init(.given(label), runs: ActionSource.accessibilityAction)] : [],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// The hint that tells VoiceOver users to choose the action from the view's actions, since a double tap doesn't
    /// act. VoiceOver says the view has actions itself, so the hint doesn't repeat it.
    static var chooseFromActions: LocalizedStringResource {
        LocalizedStringResource(
            "Choose it from the actions; a double tap does nothing",
            bundle: #bundle,
            comment: """
                VoiceOver's hint on a control people press and hold, read after VoiceOver says it has actions: what \
                holding does is offered among its actions, which VoiceOver lists when you swipe up or down, and a \
                double tap on the control deliberately does nothing. "It" is that action.
                """
        )
    }
}

#Preview("Hold action") {
    ThemesPreview {
        HoldActionPreview()
    }
}

/// A symbol to hold, with a ring that fills as it's held, in a preview: the kit's ring drawn on its own, as the
/// atoms' previews show only atoms.
private struct HoldActionPreview: View {
    @State private var held = 0.0
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let arc = TrackLook.fill(tone: .danger, isEnabled: true, in: theme.palette)
        Icon(systemImage: "sos", coloring: .danger, textStyle: .title2)
            .padding(theme.spacing.large)
            .overlay {
                RingRenderer(track: theme.palette.fill, arcs: [RingRenderer.Arc(start: 0, end: held, color: arc)])
            }
            .holdAction(duration: .seconds(2), progress: $held, label: "Send alert") { _ in }
    }
}
