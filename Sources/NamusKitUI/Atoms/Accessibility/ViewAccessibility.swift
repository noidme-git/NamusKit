import SwiftUI

/// How people reach one of the kit's views without seeing it or touching it precisely: what VoiceOver reads of it,
/// which is also the name Voice Control answers to, and, for a control, the least area it takes taps over.
///
/// Each view works out its accessibility as a value, from its state, and applies it with `viewAccessibility(_:)`, the
/// one place the kit's accessibility modifiers are written. So what VoiceOver hears of a view is decided in one place
/// per view. The tests check the value each view works out, and, through ``AppliedAccessibility``, that the view
/// drawn applies it, as they check what the view writes to the log.
///
/// ```swift
/// static func accessibility(name: String) -> ViewAccessibility {
///     ViewAccessibility(
///         isHidden: name.isEmpty,
///         element: .ignoringParts,
///         label: .text(Text(verbatim: name)),
///         traits: .isImage
///     )
/// }
/// ```
struct ViewAccessibility: Equatable, Sendable {
    /// Where the label VoiceOver reads comes from.
    enum Label: Equatable, Sendable {
        /// The view's own words, as SwiftUI reads them: a text's characters, a button's title, an element's parts.
        case own
        /// These words, in place of the view's own.
        case text(Text)
        /// The label a style is given in its configuration, such as a toggle's or a gauge's, which the style reads in.
        case configuration

        /// The words given in place of the view's own; nil where the label is the view's or the configuration's.
        var text: Text? {
            if case .text(let text) = self { text } else { nil }
        }
    }

    /// How the view's parts make up what VoiceOver reads.
    enum Element: Equatable, Sendable {
        /// As SwiftUI makes them: the view's parts, each read on its own.
        case asDrawn
        /// One element, whose label joins its parts' labels.
        case combined
        /// One element, read only by the label given here, its parts left out.
        case ignoringParts
        /// A group whose parts keep their own labels and traits.
        case container
    }

    /// Whether VoiceOver skips the view: decoration, or a part that the view around it reads.
    var isHidden = false
    /// How the view's parts make up what VoiceOver reads.
    var element = Element.asDrawn
    /// What VoiceOver reads first: what the view is.
    var label = Label.own
    /// What VoiceOver reads after the label: the view's value, such as a percentage or the time left; nil for none.
    var value: Text?
    /// What VoiceOver says the view does when it's activated; nil for none.
    var hint: Text?
    /// The traits VoiceOver hears besides the view's own, such as selected, or a toggle.
    var traits: AccessibilityTraits = []
    /// For a control, the least it takes taps over in each direction, ``HitArea/minimumSize``; nil for a view people
    /// don't act on, which takes taps only where it draws.
    var minimumHitSide: CGFloat?

    /// Decoration, or a part the view around it reads: VoiceOver skips it.
    static let hidden = ViewAccessibility(isHidden: true)

    /// The label of a control whose label and traits are the system control's own, such as a button in one of the
    /// kit's styles: VoiceOver reads it as the system does, and it takes taps over at least ``HitArea/minimumSize``.
    /// Give it to what a `Button` shows, its label, which is where SwiftUI looks for the area it takes taps over.
    static let control = ViewAccessibility(minimumHitSide: HitArea.minimumSize)

    /// A part people act on through a control around it, such as a swatch in a picker's button or a slider's thumb:
    /// VoiceOver skips it, since the control names it, and it takes taps over at least ``HitArea/minimumSize``.
    static let controlPart = ViewAccessibility(isHidden: true, minimumHitSide: HitArea.minimumSize)

    /// A `Button` drawn as a toggle by one of the kit's toggle styles: read by `label`, as a toggle, and as selected
    /// while it's on. Its label takes taps as a ``control`` does.
    static func toggle(isOn: Bool, label: Label = .own) -> ViewAccessibility {
        ViewAccessibility(label: label, traits: isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    /// Whether people act on the view: it takes taps over a minimum area.
    var isControl: Bool {
        minimumHitSide != nil
    }
}

/// The ``ViewAccessibility`` values applied in a part of the view tree: each value a view there gave
/// `viewAccessibility(_:)`, inner views first.
///
/// Nothing in an app reads it, and SwiftUI gathers a preference only for a view above that reads it, so it costs an
/// app nothing. The tests draw a component as an app does and read this off it, so a component that stopped applying
/// its label, traits or tap area fails there.
struct AppliedAccessibility: PreferenceKey {
    static let defaultValue: [ViewAccessibility] = []

    static func reduce(value: inout [ViewAccessibility], nextValue: () -> [ViewAccessibility]) {
        value += nextValue()
    }
}

extension View {
    /// Gives VoiceOver, Voice Control and touch what `accessibility` says: the one place the kit's views apply their
    /// accessibility.
    func viewAccessibility(_ accessibility: ViewAccessibility) -> some View {
        modifier(ViewAccessibilityModifier(accessibility: accessibility, configurationLabel: EmptyView()))
    }

    /// Gives VoiceOver, Voice Control and touch what `accessibility` says, reading `configurationLabel`, a style's
    /// label, where its label is ``ViewAccessibility/Label/configuration``.
    func viewAccessibility(_ accessibility: ViewAccessibility, configurationLabel: some View) -> some View {
        modifier(ViewAccessibilityModifier(accessibility: accessibility, configurationLabel: configurationLabel))
    }
}

/// Applies a ``ViewAccessibility``, and reports it as ``AppliedAccessibility``. Its element, label source and tap area
/// are fixed for each kind of view, so the branches below never change for a view while it's shown, and it keeps its
/// identity.
private struct ViewAccessibilityModifier<ConfigurationLabel: View>: ViewModifier {
    let accessibility: ViewAccessibility
    let configurationLabel: ConfigurationLabel

    func body(content: Content) -> some View {
        let accessibility = accessibility
        let labelText = accessibility.label.text
        return hitArea(labelled(element(content)))
            .accessibilityLabel(labelText ?? Text(verbatim: ""), isEnabled: labelText != nil)
            .accessibilityValue(accessibility.value ?? Text(verbatim: ""), isEnabled: accessibility.value != nil)
            .accessibilityHint(accessibility.hint ?? Text(verbatim: ""), isEnabled: accessibility.hint != nil)
            .accessibilityAddTraits(accessibility.traits)
            .accessibilityHidden(accessibility.isHidden)
            .transformPreference(AppliedAccessibility.self) { $0.append(accessibility) }
    }

    @ViewBuilder
    private func element(_ content: Content) -> some View {
        switch accessibility.element {
        case .asDrawn: content
        case .combined: content.accessibilityElement(children: .combine)
        case .ignoringParts: content.accessibilityElement(children: .ignore)
        case .container: content.accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    private func labelled(_ content: some View) -> some View {
        if accessibility.label == .configuration {
            content.accessibilityLabel { _ in configurationLabel }
        } else {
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
}
