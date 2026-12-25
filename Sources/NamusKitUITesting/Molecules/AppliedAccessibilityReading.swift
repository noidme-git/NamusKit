import SwiftUI
import NamusKitUI

/// What the kit's views in a view apply through `viewAccessibility(_:)`, read off the view as it's drawn, through
/// ``AppliedAccessibility``: so a test checks what a real component gives VoiceOver and touch, not a value it built.
@MainActor
package enum AppliedAccessibilityReading {
    /// Every value `view`'s views applied when drawn under `theme`, inner views first.
    package static func values(in view: some View, theme: Theme = .glass) -> [ViewAccessibility] {
        let recording = Recording()
        let renderer = ImageRenderer(
            content: view
                .theme(theme)
                .overlayPreferenceValue(AppliedAccessibility.self) { values -> Color in
                    recording.values = values
                    return Color.clear
                }
        )
        _ = renderer.cgImage
        return recording.values
    }

    /// Where the drawing leaves the values it read.
    private final class Recording {
        var values: [ViewAccessibility] = []
    }
}

/// A view drawn off screen, and kept drawn, so a test runs its accessibility actions as VoiceOver does: a swipe up or
/// down on an adjustable element, a named action, or activation. Each runs what the drawn view gave
/// `viewAccessibility(_:perform:)`, read through ``AppliedAccessibilityActions``: so a test checks what a real
/// component does when VoiceOver asks, not a value or a rule it called itself. Each drawing also notes the haptics the
/// view plays, read through ``AppliedHaptics``, so a test checks which of its changes a person feels. A test takes the
/// view away and brings it back, as a screen that goes and comes back does, with `show(false)` and `show(true)`.
@MainActor
package final class DrawnAccessibility: Redrawable {
    /// Why an action couldn't run.
    package enum Missing: Error {
        case adjustable
        case namedAction(String)
        case activation
        case escape
    }

    private let renderer: ImageRenderer<AnyView>
    private let recording: Recording
    private let theme: Theme
    /// The view as the test gave it, drawn while ``isShown``.
    private var view: AnyView
    /// Whether the view is there, or taken away as a screen that goes is.
    private var isShown = true
    /// The haptics the last drawing applied, which the next drawing's are compared with.
    private var lastHaptics: [AppliedHaptics.Haptic] = []

    /// The events of the haptics the view played since it was first drawn, in turn: each haptic whose value changed
    /// from one drawing to the next, as the system's sensory feedback plays it on a screen's next update. A drawing
    /// whose haptics differ in number from the last one's, as when a part with its own haptic appears, adds none.
    package private(set) var playedHaptics: [Theme.HapticEvent] = []

    /// Draws `view` under `theme`.
    package init(_ view: some View, theme: Theme = .glass) {
        let recording = Recording()
        self.recording = recording
        self.theme = theme
        self.view = AnyView(view)
        renderer = ImageRenderer(content: Self.recorded(AnyView(view), isShown: true, theme: theme, into: recording))
        render()
    }

    /// Draws `view` in place of what was drawn, as one view whose state carries over: what a test calls with the
    /// value an app changed, such as a choice it brought from another device, where the view was given the old one.
    package func show(_ view: some View) {
        self.view = AnyView(view)
        redrawContent()
    }

    /// Takes the view away, or brings it back as new, as a screen that goes and comes back does: what a test calls to
    /// check that work a person started outlives the view, and what the view says once it's back.
    package func show(_ isShown: Bool) {
        self.isShown = isShown
        redrawContent()
    }

    /// Draws the view again, as its state now stands, and returns what it drew: what a test calls once the view's
    /// state changed, such as after one of its actions ran or its clock moved, before it reads what the view applies.
    @discardableResult
    package func draw() -> CGImage? {
        render()
    }

    /// Every value the drawn views applied, inner views first.
    package var applied: [ViewAccessibility] {
        recording.performers.map(\.accessibility)
    }

    /// The events of the haptics the drawn views applied, inner views first: each one plays as its value changes.
    package var appliedHaptics: [Theme.HapticEvent] {
        recording.haptics.map(\.event)
    }

    /// Draws the view again, as a screen's next update does: after its tasks have changed its state, such as an
    /// image's load that finished.
    package func redraw() {
        render()
    }

    /// Draws the view as the test now gives it, shown or taken away.
    private func redrawContent() {
        renderer.content = Self.recorded(view, isShown: isShown, theme: theme, into: recording)
        render()
    }

    /// `view` under `theme` while `isShown`, else a clear space that applies nothing, leaving what it applies in
    /// `recording` each time it's drawn. The two are views of different types, so the view taken away goes, as a
    /// screen's does, and comes back as new; the same view drawn again keeps its state.
    private static func recorded(_ view: AnyView, isShown: Bool, theme: Theme, into recording: Recording) -> AnyView {
        AnyView(
            (isShown ? view : AnyView(Color.clear))
                .theme(theme)
                .overlayPreferenceValue(AppliedAccessibilityActions.self) { performers -> Color in
                    recording.performers = performers
                    return Color.clear
                }
                .overlayPreferenceValue(AppliedHaptics.self) { haptics -> Color in
                    recording.haptics = haptics
                    return Color.clear
                }
        )
    }

    /// Draws the view as it stands, and adds the haptics that played since the last drawing to ``playedHaptics``.
    @discardableResult
    private func render() -> CGImage? {
        let image = renderer.cgImage
        let haptics = recording.haptics
        if haptics.count == lastHaptics.count {
            playedHaptics += zip(lastHaptics, haptics).filter { $0.plays(as: $1) }.map(\.1.event)
        }
        lastHaptics = haptics
        return image
    }

    /// Swipes up, for `.increment`, or down on the first adjustable element whose value `matches`.
    package func adjust(
        _ direction: AccessibilityAdjustmentDirection,
        where matches: (ViewAccessibility) -> Bool = { _ in true }
    ) throws {
        guard let performer = recording.performers.first(where: {
            $0.accessibility.adjustment != nil && matches($0.accessibility)
        }), let adjustment = performer.accessibility.adjustment else {
            throw Missing.adjustable
        }
        switch direction {
        case .increment: performer.perform(adjustment.increment)
        case .decrement: performer.perform(adjustment.decrement)
        @unknown default: throw Missing.adjustable
        }
    }

    /// Runs the first action offered under `name`, in English, as VoiceOver's Actions rotor does.
    package func performAction(named name: String) throws {
        try performAction(named: name) { _ in true }
    }

    /// Runs the action offered under `name`, in English, by the first element whose value `matches`, as VoiceOver's
    /// Actions rotor does on that element: for a name a part inside it offers too, such as the "Remove" of a stepper
    /// that VoiceOver skips, as the card around it offers its steps.
    package func performAction(named name: String, where matches: (ViewAccessibility) -> Bool) throws {
        for performer in recording.performers where matches(performer.accessibility) {
            if let named = performer.accessibility.actions.first(where: { $0.name.spokenEnglish == name }) {
                performer.perform(named.action)
                return
            }
        }
        throw Missing.namedAction(name)
    }

    /// Runs the escape action of the first element whose value `matches` and has one, as VoiceOver's two-finger scrub
    /// does; inner views come first, so a view's escape is found before the one around it.
    package func escape(where matches: (ViewAccessibility) -> Bool = { _ in true }) throws {
        guard let performer = recording.performers.first(where: {
            $0.accessibility.escape != nil && matches($0.accessibility)
        }), let escape = performer.accessibility.escape else {
            throw Missing.escape
        }
        performer.perform(escape)
    }

    /// Activates the first element whose value `matches` and runs an action of its own, as a double tap does.
    package func activate(where matches: (ViewAccessibility) -> Bool = { _ in true }) throws {
        guard let performer = recording.performers.first(where: {
            $0.accessibility.activation != nil && matches($0.accessibility)
        }), let activation = performer.accessibility.activation else {
            throw Missing.activation
        }
        performer.perform(activation)
    }

    /// Activates the first element read by `name`, in English, that runs an action of its own, as Voice Control's
    /// "Tap" and the name do: a button among others, such as a bar's stop button beside the bar's own.
    package func activate(named name: String) throws {
        try activate { $0.label.words?.spokenEnglish == name }
    }

    /// Where the drawing leaves what it read.
    private final class Recording {
        var performers: [AppliedAccessibilityActions.Performer] = []
        var haptics: [AppliedHaptics.Haptic] = []
    }
}

/// What a ``ViewAccessibility`` gives VoiceOver and touch besides its words: whether it's skipped, how its parts make
/// up elements, where its label comes from, whether it has a value and a hint, its traits, whether activating it runs
/// an action of its own, how many actions it offers by name, whether it's adjustable, whether it has an escape action,
/// its tap area and whether a long press shows it large.
/// Each component's own tests check its words and actions; this is what a drawn component is checked against, since
/// the words of a countdown or a timestamp change with the moment it's drawn.
package struct AccessibilityStructure: Equatable, CustomStringConvertible {
    /// Where a label comes from.
    package enum LabelSource: Equatable {
        case own
        case words
        case wordsThenOwn
        case configuration
    }

    package let isHidden: Bool
    package let element: ViewAccessibility.Element
    package let label: LabelSource
    package let hasValue: Bool
    package let hasHint: Bool
    package let traits: AccessibilityTraits
    package let hasActivation: Bool
    package let actionCount: Int
    package let isAdjustable: Bool
    package let hasEscape: Bool
    package let minimumHitSide: CGFloat?
    package let showsLargeContentViewer: Bool

    /// The structure of `accessibility`.
    package init(_ accessibility: ViewAccessibility) {
        isHidden = accessibility.isHidden
        element = accessibility.element
        label = switch accessibility.label {
        case .own: .own
        case .words: .words
        case .wordsThenOwn: .wordsThenOwn
        case .configuration: .configuration
        }
        hasValue = accessibility.value != nil
        hasHint = accessibility.hint != nil
        traits = accessibility.traits
        hasActivation = accessibility.activation != nil
        actionCount = accessibility.actions.count
        isAdjustable = accessibility.adjustment != nil
        hasEscape = accessibility.escape != nil
        minimumHitSide = accessibility.minimumHitSide
        showsLargeContentViewer = accessibility.showsLargeContentViewer
    }

    package var description: String {
        """
        hidden=\(isHidden) element=\(element) label=\(label) value=\(hasValue) hint=\(hasHint) \
        traits=\(String(describing: traits)) activation=\(hasActivation) actions=\(actionCount) \
        adjustable=\(isAdjustable) escape=\(hasEscape) \
        hitSide=\(minimumHitSide.map { "\($0)" } ?? "none") largeContent=\(showsLargeContentViewer)
        """
    }
}

/// The words a ``ViewAccessibility`` gives VoiceOver and Voice Control, resolved in English: its label, value and hint,
/// the name of each action it offers, and the names Voice Control answers to. A drawn component is checked against
/// these as well as its ``AccessibilityStructure``, so one that read another state's words, or renamed its actions,
/// fails, not only one that changed its shape. A label the view keeps as its own (``ViewAccessibility/Label/own``)
/// has no words here: SwiftUI reads it from what's drawn. One that leads the view's own with words
/// (``ViewAccessibility/Label/wordsThenOwn(_:)``) has those words, which come first.
package struct AccessibilityWords: Equatable, CustomStringConvertible {
    package let label: String?
    package let value: String?
    package let hint: String?
    package let actionNames: [String?]
    package let inputLabels: [String?]

    /// The words of `accessibility`, in English.
    @MainActor
    package init(_ accessibility: ViewAccessibility) {
        label = switch accessibility.label {
        case .words(let words), .wordsThenOwn(let words): words.spokenEnglish
        case .own, .configuration: nil
        }
        value = accessibility.value?.spokenEnglish
        hint = accessibility.hint?.spokenEnglish
        actionNames = accessibility.actions.map(\.name.spokenEnglish)
        inputLabels = accessibility.inputLabels.map(\.spokenEnglish)
    }

    package var description: String {
        """
        label=\(label ?? "-") value=\(value ?? "-") hint=\(hint ?? "-") actions=\(actionNames.map { $0 ?? "-" }) \
        inputLabels=\(inputLabels.map { $0 ?? "-" })
        """
    }
}

extension ViewAccessibility.Words {
    /// The words as VoiceOver hears them in English: the kit's words, characters and formatted values as their
    /// string, and words given as a `Text` resolved through ``SwiftUI/Text/spokenWords``.
    @MainActor
    package var spokenEnglish: String? {
        if case .given(let text) = self {
            text.spokenWords
        } else {
            english
        }
    }
}
