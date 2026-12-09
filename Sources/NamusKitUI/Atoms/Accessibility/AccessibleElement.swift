import SwiftUI

/// What assistive technologies get from one of the kit's views: whether VoiceOver skips it, the label, value and
/// traits it reads, what activating it does, the actions it offers in place of gestures, the names Voice Control and
/// Full Keyboard Access know it by, and the least area it takes taps in.
///
/// A view decides it as a value, from its state, and applies it with `accessibleElement(_:perform:)`; the tests read
/// the same value, so what a person hears and can do is checked, not assumed, as a view's events are through its log.
///
/// ```swift
/// let element = HoldLook.element(label: label, isEnabled: isEnabled)
/// content.accessibleElement(element) { source in action(source) }
/// ```
struct AccessibleElement<Action: Hashable>: Equatable {
    /// An action offered under a name, in place of a gesture: VoiceOver lists it in its Actions rotor, and Voice
    /// Control and Full Keyboard Access offer it too.
    struct NamedAction: Equatable {
        /// What the action does, never how it's done with a gesture: "Reply", not "Swipe to reply".
        let name: Text
        /// Which of the view's actions it runs.
        let action: Action
    }

    /// Whether VoiceOver skips the view, as part of something that's read as a whole.
    var isHidden = false
    /// The words VoiceOver reads as the element's name; nil keeps the view's own, such as a control's label or the
    /// words inside the element.
    var label: Text?
    /// What VoiceOver reads after the name, such as "40 percent"; nil for none.
    var value: Text?
    /// What the element is and its state, such as a toggle that's selected.
    var traits: AccessibilityTraits = []
    /// Which of the view's actions activating the element runs, as a double tap in VoiceOver does, for an element
    /// whose tap is a gesture of the kit's own; nil leaves activating the view as it is, such as a button's action.
    var activation: Action?
    /// The actions offered under a name, in the order they're listed.
    var actions: [NamedAction] = []
    /// The names Voice Control knows the element by, besides its label; empty to use only the label.
    var inputLabels: [Text] = []
    /// The least width and height of the area the view takes taps or drags in: ``HitArea/minimumSize`` for what people
    /// act on, 0 for what they don't.
    var hitSide: CGFloat = 0

    /// An element VoiceOver skips, which takes no taps.
    static var hidden: AccessibleElement {
        AccessibleElement(isHidden: true)
    }
}

extension View {
    /// Gives this view what `element` says assistive technologies get: whether it's hidden, its label, value, traits
    /// and Voice Control names, what activating it does, and its named actions; activating it and each named action
    /// run `perform` with the action's value.
    ///
    /// It doesn't group what's inside the view into one element; do that first where the view should be read as one.
    /// Each part takes effect only when the element gives it, so the view's own label, value, activation and Voice
    /// Control names are kept where the element has none, and a change of state changes values, never the view's
    /// structure.
    func accessibleElement<Action>(
        _ element: AccessibleElement<Action>,
        perform: @escaping (Action) -> Void
    ) -> some View {
        accessibilityActivation(element.activation, perform: perform)
            .accessibilityHidden(true, isEnabled: element.isHidden)
            .accessibilityLabel(element.label ?? Text(verbatim: ""), isEnabled: element.label != nil)
            .accessibilityValue(element.value ?? Text(verbatim: ""), isEnabled: element.value != nil)
            .accessibilityAddTraits(element.traits)
            .accessibilityInputLabels(element.inputLabels, isEnabled: !element.inputLabels.isEmpty)
            .accessibilityActions {
                ForEach(element.actions, id: \.action) { named in
                    Button {
                        perform(named.action)
                    } label: {
                        named.name
                    }
                }
            }
    }

    /// Gives this view what `element` says assistive technologies get, for an element with no actions of its own.
    func accessibleElement(_ element: AccessibleElement<Never>) -> some View {
        accessibleElement(element) { _ in }
    }

    /// Makes activating this view run `perform` with `activation`, or leaves activating it as it is where that's nil.
    ///
    /// SwiftUI's activation has no switch of its own, so where there's none to add the view gets an attachment that
    /// adds nothing, of the same type: a change of state never changes the view's structure, which would reset the
    /// state of everything inside it.
    private func accessibilityActivation<Action>(
        _ activation: Action?,
        perform: @escaping (Action) -> Void
    ) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        if let activation {
            accessibilityAction { perform(activation) }
        } else {
            accessibilityHidden(false, isEnabled: false)
        }
    }
}
