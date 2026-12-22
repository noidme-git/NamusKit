import NamusKitCore
import SwiftUI

/// How many of something, with buttons to take one away and add one: a cart line's quantity.
///
/// The number sits between a minus and a plus, on the theme's field surface, as wide as its widest quantity so the
/// buttons never move. At the lowest quantity the minus becomes a trash can, where the app gives `onRemove`, so taking
/// the last one away removes the line; without it, the minus is disabled there. At the highest the plus is disabled.
/// Holding the minus or the plus repeats it, as the system's steppers do; holding the trash can removes once. While
/// the app updates the quantity, such as checking stock, the number gives way to a spinner, the buttons and VoiceOver's
/// swipes wait, and VoiceOver announces "In progress". Each step a person takes, by a button or a VoiceOver swipe,
/// plays the theme's selection haptic; a quantity the app sets plays none.
///
/// ```swift
/// QuantityStepper(value: $line.quantity, in: 1...10) {
///     cart.remove(line)
/// }
/// QuantityStepper(value: $quantity, in: 1...99, isUpdating: cart.isSaving)
/// ```
///
/// VoiceOver reads it as a group: the minus, the number as an adjustable element, "Quantity, 2", which a swipe up or
/// down changes, and the plus. A swipe down stops at the lowest quantity and never removes the line: removing is the
/// number's separate "Remove" action, where the app gives `onRemove`, or the trash can. While the app updates it, the
/// number's value is "In progress". Voice Control answers to "Decrease quantity" and "Increase quantity", and to
/// "increment" and "decrement" with "Quantity"; each button shows the theme's focus ring under a keyboard. Its buttons'
/// size, the number's role and the spacing come from ``QuantityStepperTokens`` and the theme.
///
/// It writes to the log under "ui.quantity-stepper": at info each increment, decrement and remove a person asks for,
/// with where from (a button or VoiceOver); at warning a step refused at the highest or lowest quantity, or while the
/// app updates it; and at debug each change of the quantity, by a person or by the app, and each time the app starts
/// or stops updating it. The quantity is a count, never an amount of money or an identifier.
///
/// Don't use it for a value without steps or with a wide range, such as a price: that's a ``RangeSlider`` or a field.
///
/// - Made of: two ``IconButton``s (minus or trash, and plus), the number in a text role, on the theme's field surface.
/// - Used by: ``CartRow``, ``ProductCard``, and an app's product pages.
public struct QuantityStepper: View {
    private let value: Binding<Int>
    private let rules: QuantityStepperRules
    private let valueNote: Text?

    /// Creates a quantity stepper.
    ///
    /// - Parameters:
    ///   - value: The quantity; kept within `range`, and a quantity the app sets outside it is shown and read as the
    ///     nearest end.
    ///   - range: The lowest and highest quantities.
    ///   - step: How much each tap adds or takes away; 1 by default, and at least 1.
    ///   - isUpdating: Whether the app is updating the quantity: a spinner shows and the buttons wait.
    ///   - onRemove: What taking the last one away does, such as removing the line; nil, the default, to stop at the
    ///     lowest quantity.
    public init(
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        step: Int = 1,
        isUpdating: Bool = false,
        onRemove: (() -> Void)? = nil
    ) {
        self.init(value: value, in: range, step: step, isUpdating: isUpdating, valueNote: nil, onRemove: onRemove)
    }

    /// Creates a quantity stepper whose number VoiceOver reads with `valueNote` after the quantity, such as "4, Up to 4
    /// per order": words about the quantity that a view around the stepper draws, said with each change the person
    /// makes, so VoiceOver never moves to them.
    ///
    /// - Parameters:
    ///   - value: The quantity, as ``init(value:in:step:isUpdating:onRemove:)`` takes it.
    ///   - range: The lowest and highest quantities.
    ///   - step: How much each tap adds or takes away; 1 by default, and at least 1.
    ///   - isUpdating: Whether the app is updating the quantity: the number's value is "In progress" alone.
    ///   - valueNote: The words read after the quantity; nil for none.
    ///   - onRemove: What taking the last one away does; nil, the default, to stop at the lowest quantity.
    init(
        value: Binding<Int>,
        in range: ClosedRange<Int>,
        step: Int = 1,
        isUpdating: Bool = false,
        valueNote: Text?,
        onRemove: (() -> Void)? = nil
    ) {
        self.value = value
        self.valueNote = valueNote
        rules = QuantityStepperRules(range: range, step: step, isUpdating: isUpdating, onRemove: onRemove)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// The steps a person took, each marked with the theme's selection haptic: a quantity the app sets plays none.
    @State private var steps = 0

    /// The stepper.
    public var body: some View {
        let metrics = QuantityStepperMetrics(theme.components.quantityStepper, in: theme)
        let state = rules.state(at: value.wrappedValue)
        let valueAccessibility = QuantityStepperLook.valueAccessibility(
            value: state.value,
            canRemove: rules.canRemove,
            isUpdating: rules.isUpdating,
            note: valueNote
        )
        // One button whose words, symbol and action change between minus and trash, so it keeps its identity, and
        // VoiceOver's and the keyboard's focus, as the quantity reaches the lowest.
        let decrease = QuantityStepperDecrease(state)
        HStack(spacing: metrics.spacing) {
            IconButton(
                title: Text(decrease.title),
                systemImage: decrease.systemImage,
                style: decrease.style,
                role: decrease.role
            ) {
                perform(decrease.action, source: .button)
            }
            .buttonRepeatBehavior(QuantityStepperLook.repeatBehavior(of: decrease.action))
            .disabled(!decrease.isEnabled)
            QuantityStepperValue(
                value: state.value,
                range: rules.range,
                isUpdating: rules.isUpdating,
                role: metrics.valueRole
            )
                .viewAccessibility(valueAccessibility) { (action: QuantityStepperAction) in
                    perform(action, source: .accessibility)
                }
            IconButton(
                title: Text(QuantityStepperLook.increaseWords),
                systemImage: "plus",
                style: .borderless,
                role: nil
            ) {
                perform(.increment, source: .button)
            }
            .buttonRepeatBehavior(QuantityStepperLook.repeatBehavior(of: .increment))
            .disabled(!state.canIncrement)
        }
        .controlSize(metrics.controlSize)
        .disabled(rules.isUpdating)
        .padding(.horizontal, theme.spacing.xxSmall)
        .surface(.field, in: theme.corners.smallControl)
        .viewAccessibility(QuantityStepperLook.accessibility)
        .haptic(.selection, trigger: steps)
        .onChange(of: value.wrappedValue) { _, quantity in
            QuantityStepperEvents(log: log).changed(quantity)
        }
        .onChange(of: rules.isUpdating) { _, isUpdating in
            QuantityStepperLook.updatingChanged(
                isUpdating,
                events: QuantityStepperEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }

    /// Runs `action`, asked for from `source`: a step it takes is marked with the theme's selection haptic.
    private func perform(_ action: QuantityStepperAction, source: InputSource) {
        if rules.perform(action, source: source, value: value, events: QuantityStepperEvents(log: log)) {
            steps += 1
        }
    }
}

/// The stepper's first button at a quantity: the minus, disabled at the lowest quantity, or there the trash can
/// where the app removes the line. Its values change between the two; the button stays one view.
struct QuantityStepperDecrease {
    /// Its spoken name and Voice Control's: "Decrease quantity" or "Remove".
    let title: LocalizedStringResource
    /// Its symbol: a minus or a trash can.
    let systemImage: String
    /// How it's drawn: borderless, in danger for the trash can.
    let style: IconButton.Style
    /// Its role: destructive for the trash can.
    let role: ButtonRole?
    /// What a tap asks for.
    let action: QuantityStepperAction
    /// Whether it takes taps.
    let isEnabled: Bool

    /// The button at `state`.
    init(_ state: QuantityStepperState) {
        if state.removesOnDecrement {
            title = KitWords.removeLine
            systemImage = "trash"
            style = .borderless(.danger)
            role = .destructive
            action = .remove
            isEnabled = true
        } else {
            title = QuantityStepperLook.decreaseWords
            systemImage = "minus"
            style = .borderless
            role = nil
            action = .decrement
            isEnabled = state.canDecrement
        }
    }
}

/// The number between a stepper's buttons, or a spinner while the app updates it, as wide as its widest number so
/// the buttons don't move: the range's two ends, drawn hidden under it, hold its width.
private struct QuantityStepperValue: View {
    let value: Int
    let range: ClosedRange<Int>
    let isUpdating: Bool
    let role: TextRole

    var body: some View {
        ZStack {
            number(range.lowerBound)
                .hidden()
            number(range.upperBound)
                .hidden()
            number(value)
                .opacity(isUpdating ? 0 : 1)
            if isUpdating {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    /// `quantity` as the stepper writes it.
    private func number(_ quantity: Int) -> some View {
        Text(quantity, format: .number)
            .monospacedDigit()
            .textRole(role)
            .lineLimit(1)
    }
}

/// What VoiceOver and Voice Control hear of a quantity stepper.
enum QuantityStepperLook {
    /// What VoiceOver hears of the stepper: a group, so its buttons and its number keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the number: "Quantity", with the quantity as its value, then `note` where there is one,
    /// such as "4, Up to 4 per order", or "In progress" alone while the app updates it, adjusted by a swipe up or
    /// down, and a "Remove" action where the app removes the line. Voice Control answers to "Quantity".
    static func valueAccessibility(
        value: Int,
        canRemove: Bool,
        isUpdating: Bool = false,
        note: Text? = nil
    ) -> ViewAccessibility {
        let shown: ViewAccessibility.Words = if isUpdating {
            InProgressAnnouncement.value
        } else if let note, let words = SpokenList.joined([Text(value, format: .number), note]) {
            .given(words)
        } else {
            .formatted(value, format: IntegerFormatStyle<Int>.number)
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(KitWords.quantity)),
            value: shown,
            actions: canRemove ? [removeAction] : [],
            adjustment: ViewAccessibility.Adjustment(
                increment: QuantityStepperAction.increment,
                decrement: QuantityStepperAction.decrement
            ),
            inputLabels: [.kit(KitWords.quantity)]
        )
    }

    /// Whether holding the button for `action` repeats it: the minus and the plus repeat, as the system's steppers do;
    /// the trash can never does, so a hold removes the line once.
    static func repeats(_ action: QuantityStepperAction) -> Bool {
        action != .remove
    }

    /// The repeat behaviour of the button for `action`, as ``repeats(_:)`` decides.
    static func repeatBehavior(of action: QuantityStepperAction) -> ButtonRepeatBehavior {
        repeats(action) ? .enabled : .disabled
    }

    /// The app started or stopped updating the quantity: written to `events`, and announced in `locale` through
    /// `announcer` as it starts.
    @MainActor
    static func updatingChanged(
        _ isUpdating: Bool,
        events: QuantityStepperEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        events.updating(isUpdating)
        guard isUpdating else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }

    /// VoiceOver's "Remove" action, which removes the line.
    static var removeAction: ViewAccessibility.NamedAction {
        ViewAccessibility.NamedAction(.kit(KitWords.removeLine), runs: QuantityStepperAction.remove)
    }

    /// "Decrease quantity".
    static var decreaseWords: LocalizedStringResource {
        LocalizedStringResource(
            "Decrease quantity",
            bundle: #bundle,
            comment: "The spoken name of a stepper's minus button, which takes one item away."
        )
    }

    /// "Increase quantity".
    static var increaseWords: LocalizedStringResource {
        LocalizedStringResource(
            "Increase quantity",
            bundle: #bundle,
            comment: "The spoken name of a stepper's plus button, which adds one item."
        )
    }
}

/// What a quantity stepper writes to the log, under "ui.quantity-stepper": each step and remove a person asks for,
/// a refused step, each change of the quantity, and the app updating it.
struct QuantityStepperEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.quantity-stepper"

    /// Events written to `log`, under the stepper's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person added one, from `source`.
    func incremented(source: InputSource) {
        log.info("incremented source=\(name: source)")
    }

    /// A person took one away, from `source`.
    func decremented(source: InputSource) {
        log.info("decremented source=\(name: source)")
    }

    /// A person asked to remove the line, from `source`.
    func removeTapped(source: InputSource) {
        log.info("removeTapped source=\(name: source)")
    }

    /// A person asked for one more at the highest quantity, and was refused.
    func atMaximum() {
        log.warning("atMaximum")
    }

    /// A person asked for one fewer at the lowest quantity, and was refused: a step never removes the line.
    func atMinimum() {
        log.warning("atMinimum")
    }

    /// A person asked for a step or a remove while the app was updating the quantity, and was refused.
    func refusedWhileUpdating() {
        log.warning("refused reason=updating")
    }

    /// The quantity changed to `value`, by a person or by the app.
    func changed(_ value: Int) {
        log.debug("value n=\(value)")
    }

    /// The app started or stopped updating the quantity.
    func updating(_ isUpdating: Bool) {
        log.debug("updating isOn=\(isUpdating)")
    }
}

/// A quantity stepper's buttons, number and spacing where it's drawn: its tokens over the theme's.
struct QuantityStepperMetrics: Hashable {
    /// The control size of its buttons.
    let controlSize: ControlSize
    /// The role of its number.
    let valueRole: TextRole
    /// The space between its buttons and number.
    let spacing: CGFloat

    /// The metrics of a stepper with `tokens` in `theme`.
    init(_ tokens: QuantityStepperTokens, in theme: ResolvedTheme) {
        controlSize = tokens.controlSize ?? .small
        valueRole = tokens.valueRole ?? .label
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}

#Preview("Quantity stepper") {
    @Previewable @State var quantity = 2
    ThemesPreview {
        QuantityStepper(value: $quantity, in: 1...10) {}
        QuantityStepper(value: .constant(1), in: 1...10) {}
        QuantityStepper(value: .constant(10), in: 1...10)
        QuantityStepper(value: .constant(3), in: 1...10, isUpdating: true)
    }
}
