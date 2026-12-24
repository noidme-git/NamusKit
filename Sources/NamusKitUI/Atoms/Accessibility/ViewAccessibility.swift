import SwiftUI

/// How people reach one of the kit's views without seeing it or touching it precisely: what VoiceOver reads of it,
/// which is also the name Voice Control answers to, with any other names it answers to; what activating it does and the
/// actions it offers by name in place of a gesture, which Voice Control and Full Keyboard Access offer too; and, for a
/// control, the least area it takes taps over.
///
/// The one seam between the kit's views and VoiceOver, as a view's events are between it and the log. Each view works
/// out its accessibility as a value, from its state, and applies it with `viewAccessibility(_:)`, or, where it offers
/// actions, `viewAccessibility(_:perform:)`: the one place the kit's accessibility modifiers are written. Its words
/// are ``Words``, kept as what they're made of, so a test reads them in any language without a screen reader, and its
/// actions are ``ActionValue``s, kept as the view's own action values, so a test reads which action each runs. The
/// tests check the value each view works out, and, through ``AppliedAccessibility``, that the view drawn applies it,
/// as they check what the view writes to the log.
///
/// ```swift
/// static func accessibility(for status: DeliveryStatus) -> ViewAccessibility {
///     ViewAccessibility(element: .ignoringParts, label: .words(.kit(status.spokenName)))
/// }
///
/// var body: some View {
///     mark.viewAccessibility(Self.accessibility(for: status))
/// }
/// ```
///
/// A view whose gesture does something offers it by name, and is told which of its actions was chosen:
///
/// ```swift
/// content.viewAccessibility(HoldLook.accessibility(label: label, isEnabled: isEnabled)) { (source: ActionSource) in
///     action(source)
/// }
/// ```
///
/// Open to the package's other kits with ``hidden``, so their decoration, such as a start-up mark, is skipped here too.
package struct ViewAccessibility: Equatable, Sendable {
    /// Words VoiceOver reads, kept as what they're made of, so a test can read them in any language.
    package enum Words: Equatable, Sendable {
        /// The kit's own words, from its String Catalog, with any values in them written in the reader's locale.
        case kit(LocalizedStringResource)
        /// Words as a `Text`, read as they are: the app's own, or the kit's around the app's, such as a count and
        /// the noun the app gave for it.
        case given(Text)
        /// Characters read one at a time, such as a code's digits.
        case characters(String)
        /// A value written by its format style in the reader's locale: a count, a percentage, an amount, a length of
        /// time or a date. Make one with ``formatted(_:format:)``.
        case formatted(FormattedValue)

        /// `value` written by `style` in the reader's locale, such as "4 minutes, 32 seconds", "67%", "499.50 Indian
        /// rupees" or "Friday, 4 December 2026 at 2:05 PM".
        package static func formatted<Style: FormatStyle & Sendable>(
            _ value: Style.FormatInput,
            format style: Style
        ) -> Words where Style.FormatInput: Hashable & Sendable, Style.FormatOutput == String {
            .formatted(FormattedValue(value, format: style))
        }

        /// The words as a `Text`, in `locale`: the kit's words looked up in its String Catalog for that locale, and a
        /// value written as that locale writes it.
        package func text(in locale: Locale) -> Text {
            switch self {
            case .kit(var resource):
                resource.locale = locale
                return Text(resource)
            case .given(let text):
                return text
            case .characters(let characters):
                return Text(verbatim: characters).speechSpellsOutCharacters()
            case .formatted(let formatted):
                return Text(verbatim: formatted.string(in: locale))
            }
        }
    }

    /// A value and the format style that writes it, compared by both.
    package struct FormattedValue: Equatable, Sendable {
        private let value: any Hashable & Sendable
        private let style: any Hashable & Sendable
        private let write: @Sendable (Locale) -> String

        /// `value`, written by `style`.
        package init<Style: FormatStyle & Sendable>(_ value: Style.FormatInput, format style: Style)
        where Style.FormatInput: Hashable & Sendable, Style.FormatOutput == String {
            self.value = value
            self.style = style
            write = { style.locale($0).format(value) }
        }

        /// The value as `locale` writes it.
        package func string(in locale: Locale) -> String {
            write(locale)
        }

        /// Whether two are the same value written by the same style.
        package static func == (lhs: FormattedValue, rhs: FormattedValue) -> Bool {
            AnyHashable(lhs.value) == AnyHashable(rhs.value) && AnyHashable(lhs.style) == AnyHashable(rhs.style)
        }
    }

    /// Which of a view's actions an accessibility action runs: a value of the view's own action type, such as the
    /// ``ActionSource`` a gesture modifier tells its action, or the corner a floating view moves to, compared by value.
    ///
    /// It's kept as that value, so the value stays `Equatable` and `Sendable` whatever a view's actions are, and
    /// `viewAccessibility(_:perform:)` hands it back to the view as its own type.
    package struct ActionValue: Hashable, Sendable {
        private let base: any Hashable & Sendable

        /// The action `value` names.
        package init(_ value: some Hashable & Sendable) {
            base = value
        }

        /// The value as `type`; nil where it's a value of another type.
        package func value<Value>(as type: Value.Type) -> Value? {
            base as? Value
        }

        /// Whether two name the same action: equal values of one type.
        package static func == (lhs: ActionValue, rhs: ActionValue) -> Bool {
            lhs.hashable == rhs.hashable
        }

        /// Hashes the value, as equal values hash alike.
        package func hash(into hasher: inout Hasher) {
            hasher.combine(hashable)
        }

        /// The value, type-erased for comparing and hashing.
        private var hashable: AnyHashable {
            AnyHashable(base)
        }
    }

    /// An action offered under a name in place of a gesture: VoiceOver lists it in its Actions rotor, and Voice Control
    /// and Full Keyboard Access offer it too.
    package struct NamedAction: Equatable, Sendable {
        /// What the action does, never how it's done with a gesture: "Reply", not "Swipe to reply".
        package let name: Words
        /// Which of the view's actions it runs.
        package let action: ActionValue

        /// The action that runs `action`, offered under `name`.
        package init(_ name: Words, runs action: some Hashable & Sendable) {
            self.name = name
            self.action = ActionValue(action)
        }
    }

    /// What moves an adjustable view's value a step, as VoiceOver's swipe up and down do on a rating or a page
    /// indicator: a value of the view's own action type for each way, which `viewAccessibility(_:perform:)` hands
    /// back to the view.
    package struct Adjustment: Equatable, Sendable {
        /// The action a swipe up runs: one more star, the next page.
        package let increment: ActionValue
        /// The action a swipe down runs: one star fewer, the page before.
        package let decrement: ActionValue

        /// Runs `increment` for a swipe up and `decrement` for a swipe down.
        package init(increment: some Hashable & Sendable, decrement: some Hashable & Sendable) {
            self.increment = ActionValue(increment)
            self.decrement = ActionValue(decrement)
        }
    }

    /// Where the label VoiceOver reads comes from.
    package enum Label: Equatable, Sendable {
        /// The view's own words, as SwiftUI reads them: a text's characters, a button's title, an element's parts.
        case own
        /// These words, in place of the view's own.
        case words(Words)
        /// These words, then the view's own: a control the kit names, which reads what the app drew in it after its
        /// name, such as a call made small, "Return to call", then who's on it. SwiftUI reads a view's own words only
        /// into its label, never into its value, so they follow the name there.
        case wordsThenOwn(Words)
        /// The label a style is given in its configuration, such as a toggle's or a gauge's, which the style reads in.
        case configuration

        /// The words given in place of the view's own; nil for any other label.
        package var words: Words? {
            if case .words(let words) = self { words } else { nil }
        }
    }

    /// How the view's parts make up what VoiceOver reads.
    package enum Element: Equatable, Sendable {
        /// As SwiftUI makes them: the view's parts, each read on its own.
        case asDrawn
        /// One element, whose label joins its parts' labels.
        case combined
        /// One element, read only by the label given here, its parts left out.
        case ignoringParts
        /// A group whose parts keep their own labels and traits.
        case container

        /// How SwiftUI makes the element from the view's parts; nil where it leaves them as they're drawn.
        package var children: AccessibilityChildBehavior? {
            switch self {
            case .asDrawn: nil
            case .combined: .combine
            case .ignoringParts: .ignore
            case .container: .contain
            }
        }
    }

    /// Whether VoiceOver skips the view: decoration, or a part that the view around it reads.
    package var isHidden = false
    /// How the view's parts make up what VoiceOver reads.
    package var element = Element.asDrawn
    /// What VoiceOver reads first: what the view is.
    package var label = Label.own
    /// What VoiceOver reads after the label: the view's value, such as a percentage or the time left; nil for none.
    package var value: Words?
    /// What VoiceOver says the view does when it's activated; nil for none.
    package var hint: Words?
    /// The traits VoiceOver hears besides the view's own, such as selected, or a toggle.
    package var traits: AccessibilityTraits = []
    /// Which of the view's actions activating it runs, as a double tap in VoiceOver does: a gesture of the kit's own,
    /// or a button's action through the seam that writes it; nil leaves a button's activation as the system's.
    package var activation: ActionValue?
    /// The actions offered under a name in place of the view's gestures, in the order they're listed.
    package var actions: [NamedAction] = []
    /// What moves the view's value a step, for a view that's adjustable, as a slider is: VoiceOver says so, and a
    /// swipe up or down runs the ``Adjustment``'s action; nil for a view that isn't. Only a view applied with
    /// `viewAccessibility(_:perform:)` can be.
    package var adjustment: Adjustment?
    /// Which of the view's actions VoiceOver's escape runs, its two-finger scrub, as it does on a sheet or a
    /// full-screen view that closes; nil for a view that doesn't close, where escape goes on to the view around it.
    package var escape: ActionValue?
    /// The names Voice Control answers to, the first the one it shows over the view; empty to answer to the label
    /// alone. A control that shows only a symbol lists its label first, then any other name people might say for it.
    package var inputLabels: [Words] = []
    /// For a control, the least it takes taps over in each direction, ``HitArea/minimumSize``; nil for a view people
    /// don't act on, which takes taps only where it draws.
    package var minimumHitSide: CGFloat?
    /// Whether a long press at the largest text sizes shows the view large, for a view that doesn't grow with the
    /// text, as a tab bar's items don't.
    package var showsLargeContentViewer = false
    /// Where VoiceOver reads the view among the views beside it: those with a higher priority first, and those with
    /// the same in the order they're drawn, as they are at 0.
    package var sortPriority: Double = 0

    /// What VoiceOver, Voice Control and touch get from a view, each part as its parameter says; by default, all as
    /// drawn.
    package init(
        isHidden: Bool = false,
        element: Element = .asDrawn,
        label: Label = .own,
        value: Words? = nil,
        hint: Words? = nil,
        traits: AccessibilityTraits = [],
        activation: ActionValue? = nil,
        actions: [NamedAction] = [],
        adjustment: Adjustment? = nil,
        escape: ActionValue? = nil,
        inputLabels: [Words] = [],
        minimumHitSide: CGFloat? = nil,
        showsLargeContentViewer: Bool = false,
        sortPriority: Double = 0
    ) {
        self.isHidden = isHidden
        self.element = element
        self.label = label
        self.value = value
        self.hint = hint
        self.traits = traits
        self.activation = activation
        self.actions = actions
        self.adjustment = adjustment
        self.escape = escape
        self.inputLabels = inputLabels
        self.minimumHitSide = minimumHitSide
        self.showsLargeContentViewer = showsLargeContentViewer
        self.sortPriority = sortPriority
    }

    /// Decoration, or a part the view around it reads: VoiceOver skips it.
    package static let hidden = ViewAccessibility(isHidden: true)

    /// The label of a control whose label and traits are the system control's own, such as a button in one of the
    /// kit's styles: VoiceOver reads it as the system does, and it takes taps over at least ``HitArea/minimumSize``.
    /// Give it to what a `Button` shows, its label, which is where SwiftUI looks for the area it takes taps over.
    package static let control = ViewAccessibility(minimumHitSide: HitArea.minimumSize)

    /// A part people act on through a control around it, such as a swatch in a picker's button or a slider's thumb:
    /// VoiceOver skips it, since the control names it, and it takes taps over at least ``HitArea/minimumSize``.
    package static let controlPart = ViewAccessibility(isHidden: true, minimumHitSide: HitArea.minimumSize)

    /// A `Button` drawn as a toggle by one of the kit's toggle styles: read by `label`, as a toggle, and as selected
    /// while it's on; while it's mixed (`isMixed`), standing for several values some of which are on, as "Select all"
    /// over a list, it's read with "Mixed" as its value, and not as selected. Its label takes taps as a ``control``
    /// does.
    package static func toggle(isOn: Bool, isMixed: Bool = false, label: Label = .own) -> ViewAccessibility {
        guard !isMixed else {
            return ViewAccessibility(label: label, value: .kit(KitWords.mixed), traits: .isToggle)
        }
        return ViewAccessibility(label: label, traits: isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    /// One element read only by `words`, its parts left out, with `traits`: a mark, a symbol or a formatted text that
    /// says one thing.
    package static func reading(
        _ words: Words,
        value: Words? = nil,
        traits: AccessibilityTraits = []
    ) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(words), value: value, traits: traits)
    }

    /// Whether people act on the view: it takes taps over a minimum area.
    package var isControl: Bool {
        minimumHitSide != nil
    }
}

extension View {
    /// Gives VoiceOver, Voice Control and touch what `accessibility` says: the one place the kit's views apply their
    /// accessibility. For a view that offers no actions of its own; one that does applies it with
    /// `viewAccessibility(_:perform:)`.
    package func viewAccessibility(_ accessibility: ViewAccessibility) -> some View {
        viewAccessibility(accessibility, configurationLabel: EmptyView())
    }

    /// Gives VoiceOver, Voice Control and touch what `accessibility` says, reading `configurationLabel`, a style's
    /// label, where its label is ``ViewAccessibility/Label/configuration``.
    package func viewAccessibility(_ accessibility: ViewAccessibility, configurationLabel: some View) -> some View {
        modifier(
            ViewAccessibilityModifier(
                accessibility: accessibility,
                configurationLabel: configurationLabel,
                perform: { _ in assertionFailure("An accessibility action ran on a view that doesn't perform any") }
            )
        )
    }

    /// Gives VoiceOver, Voice Control and touch what `accessibility` says, and runs `perform` with the action's value
    /// when activating the view, or one of its named actions, asks for one: the view's own action type, such as the
    /// ``ActionSource`` a gesture modifier tells its action. A style's view, such as a toggle's, gives its label as
    /// `configurationLabel`, read where its label is ``ViewAccessibility/Label/configuration``.
    package func viewAccessibility<Action: Hashable & Sendable>(
        _ accessibility: ViewAccessibility,
        configurationLabel: some View = EmptyView(),
        perform: @escaping (Action) -> Void
    ) -> some View {
        modifier(
            ViewAccessibilityModifier(
                accessibility: accessibility,
                configurationLabel: configurationLabel,
                perform: { value in
                    guard let action = value.value(as: Action.self) else {
                        assertionFailure("An accessibility action isn't one of the view's own")
                        return
                    }
                    perform(action)
                }
            )
        )
    }
}

/// Applies a ``ViewAccessibility``, and reports it as ``AppliedAccessibility``, with what runs its actions as
/// ``AppliedAccessibilityActions``. Its label source, tap area and large content viewer are fixed for each kind of
/// view, and whether its parts make one element or are left as drawn, so the branches below never change for a view
/// while it's shown, and it keeps its identity: the kind of element, the activation and the named actions change only
/// values.
private struct ViewAccessibilityModifier<ConfigurationLabel: View>: ViewModifier {
    let accessibility: ViewAccessibility
    let configurationLabel: ConfigurationLabel
    let perform: (ViewAccessibility.ActionValue) -> Void

    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let accessibility = accessibility
        let locale = locale
        let perform = perform
        let label = accessibility.label.words?.text(in: locale)
        let value = accessibility.value?.text(in: locale)
        let hint = accessibility.hint?.text(in: locale)
        let inputLabels = accessibility.inputLabels.map { $0.text(in: locale) }
        return escapable(adjustable(activated(largeContent(hitArea(labelled(element(content)))))))
            .accessibilityLabel(label ?? Text(verbatim: ""), isEnabled: label != nil)
            .accessibilityValue(value ?? Text(verbatim: ""), isEnabled: value != nil)
            .accessibilityHint(hint ?? Text(verbatim: ""), isEnabled: hint != nil)
            .accessibilityInputLabels(inputLabels, isEnabled: !inputLabels.isEmpty)
            .accessibilityAddTraits(accessibility.traits)
            .accessibilityHidden(accessibility.isHidden)
            .accessibilitySortPriority(accessibility.sortPriority)
            .accessibilityActions {
                ForEach(accessibility.actions, id: \.action) { named in
                    Button {
                        perform(named.action)
                    } label: {
                        named.name.text(in: locale)
                    }
                }
            }
            .transformPreference(AppliedAccessibility.self) { $0.append(accessibility) }
            .transformPreference(AppliedAccessibilityActions.self) {
                $0.append(AppliedAccessibilityActions.Performer(accessibility: accessibility, perform: perform))
            }
    }

    @ViewBuilder
    private func element(_ content: Content) -> some View {
        if let children = accessibility.element.children {
            content.accessibilityElement(children: children)
        } else {
            content
        }
    }

    /// Makes activating the view run ``perform`` with the activation's action, or leaves activating it as it is where
    /// there's none. SwiftUI's activation has no switch of its own, so where there's none the view gets an attachment
    /// that adds nothing, of the same type: a change of activation never changes the view's structure.
    private func activated<Activated: View>(
        _ content: Activated
    ) -> ModifiedContent<Activated, AccessibilityAttachmentModifier> {
        if let activation = accessibility.activation {
            let perform = perform
            return content.accessibilityAction { perform(activation) }
        }
        return content.accessibilityHidden(false, isEnabled: false)
    }

    /// Makes VoiceOver's escape run ``perform`` with the escape's action, or leaves escape to the views around where
    /// there's none: an attachment that adds nothing, of the same type, as activation's, so the view's structure never
    /// changes.
    private func escapable<Escapable: View>(
        _ content: Escapable
    ) -> ModifiedContent<Escapable, AccessibilityAttachmentModifier> {
        if let escape = accessibility.escape {
            let perform = perform
            return content.accessibilityAction(.escape) { perform(escape) }
        }
        return content.accessibilityHidden(false, isEnabled: false)
    }

    /// Makes the view adjustable where its accessibility says it is: a swipe up or down in VoiceOver runs ``perform``
    /// with the adjustment's action that way. Whether a view is adjustable is fixed for each kind of view, so the
    /// branch never changes while it's shown.
    @ViewBuilder
    private func adjustable(_ content: some View) -> some View {
        if let adjustment = accessibility.adjustment {
            let perform = perform
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: perform(adjustment.increment)
                case .decrement: perform(adjustment.decrement)
                @unknown default: break
                }
            }
        } else {
            content
        }
    }

    /// Gives the view the label a style reads in, or words before its own; any other label is applied with the rest.
    @ViewBuilder
    private func labelled(_ content: some View) -> some View {
        switch accessibility.label {
        case .configuration:
            content.accessibilityLabel { _ in configurationLabel }
        case .wordsThenOwn(let words):
            let locale = locale
            content.accessibilityLabel { own in
                words.text(in: locale)
                own
            }
        case .own, .words:
            content
        }
    }

    @ViewBuilder
    private func hitArea(_ content: some View) -> some View {
        if let side = accessibility.minimumHitSide {
            content.minimumHitArea(side)
        } else {
            content
        }
    }

    @ViewBuilder
    private func largeContent(_ content: some View) -> some View {
        if accessibility.showsLargeContentViewer {
            content.accessibilityShowsLargeContentViewer()
        } else {
            content
        }
    }
}
