import NamusKitCore
import SwiftUI

/// How many of something, with buttons to take one away and add one: a cart line's quantity.
///
/// The number sits between a minus and a plus, on the theme's field surface. At the lowest quantity the minus becomes
/// a trash can, where the app gives `onRemove`, so taking the last one away removes the line; without it, the minus is
/// disabled there. At the highest the plus is disabled. Holding a button repeats it, as the system's steppers do. While
/// the app updates the quantity, such as checking stock, the number gives way to a spinner and the buttons wait. Each
/// change of the quantity plays the theme's selection haptic.
///
/// ```swift
/// QuantityStepper(value: $line.quantity, in: 1...10) {
///     cart.remove(line)
/// }
/// QuantityStepper(value: $quantity, in: 1...99, isUpdating: cart.isSaving)
/// ```
///
/// VoiceOver reads it as a group: the minus, the number as an adjustable element, "Quantity, 2", which a swipe up or
/// down changes, with a "Remove" action where the app gives `onRemove`, and the plus. Voice Control answers to
/// "Decrease quantity" and "Increase quantity", and to "increment" and "decrement" with "Quantity"; each button shows
/// the theme's focus ring under a keyboard. Its buttons' size, the number's role and the spacing come from
/// ``QuantityStepperTokens`` and the theme.
///
/// It writes to the log under "ui.quantity-stepper": at info each increment, decrement and remove a person asks for,
/// with where from (a button or VoiceOver), at warning an increment refused at the highest quantity, and at debug each
/// change of the quantity, by a person or by the app. The quantity is a count, never an amount of money or an
/// identifier.
///
/// Don't use it for a value without steps or with a wide range, such as a price: that's a ``RangeSlider`` or a field.
///
/// - Made of: two ``IconButton``s (minus or trash, and plus), the number in a text role, on the theme's field surface.
/// - Used by: an app's cart rows and product pages.
public struct QuantityStepper: View {
    private let value: Binding<Int>
    private let rules: QuantityStepperRules
    private let isUpdating: Bool

    /// Creates a quantity stepper.
    ///
    /// - Parameters:
    ///   - value: The quantity; kept within `range`.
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
        self.value = value
        rules = QuantityStepperRules(range: range, step: step, onRemove: onRemove)
        self.isUpdating = isUpdating
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The stepper.
    public var body: some View {
        let metrics = QuantityStepperMetrics(theme.components.quantityStepper, in: theme)
        let state = rules.state(at: value.wrappedValue)
        let valueAccessibility = QuantityStepperLook.valueAccessibility(
            value: value.wrappedValue,
            canRemove: rules.canRemove
        )
        HStack(spacing: metrics.spacing) {
            if state.removesOnDecrement {
                IconButton(
                    title: Text(QuantityStepperLook.removeWords),
                    systemImage: "trash",
                    style: .borderless(.danger),
                    role: .destructive
                ) {
                    perform(.remove, source: .button)
                }
            } else {
                IconButton(
                    title: Text(QuantityStepperLook.decreaseWords),
                    systemImage: "minus",
                    style: .borderless,
                    role: nil
                ) {
                    perform(.decrement, source: .button)
                }
                .disabled(!state.canDecrement)
            }
            QuantityStepperValue(value: value.wrappedValue, isUpdating: isUpdating, role: metrics.valueRole)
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
            .disabled(!state.canIncrement)
        }
        .controlSize(metrics.controlSize)
        .buttonRepeatBehavior(.enabled)
        .disabled(isUpdating)
        .padding(.horizontal, theme.spacing.xxSmall)
        .surface(.field, in: theme.corners.smallControl)
        .viewAccessibility(QuantityStepperLook.accessibility)
        .haptic(.selection, trigger: value.wrappedValue)
        .onChange(of: value.wrappedValue) { _, quantity in
            QuantityStepperEvents(log: log).changed(quantity)
        }
    }

    /// Runs `action`, asked for from `source`.
    private func perform(_ action: QuantityStepperAction, source: InputSource) {
        rules.perform(action, source: source, value: value, events: QuantityStepperEvents(log: log))
    }
}

/// What a person asks a quantity stepper for: one more, one fewer, or to remove the line.
enum QuantityStepperAction: Hashable, Sendable {
    case increment
    case decrement
    case remove
}

/// What a quantity stepper can do at its quantity.
struct QuantityStepperState: Equatable {
    /// The quantity, kept within the range.
    let value: Int
    /// Whether a minus is possible: the quantity is above the lowest.
    let canDecrement: Bool
    /// Whether a plus is possible: the quantity is below the highest.
    let canIncrement: Bool
    /// Whether the minus is a trash can: at the lowest quantity, where the app removes the line.
    let removesOnDecrement: Bool

    /// The state at `value` within `range`, where the app removes the line or doesn't.
    init(value: Int, range: ClosedRange<Int>, canRemove: Bool) {
        self.value = min(max(value, range.lowerBound), range.upperBound)
        canDecrement = self.value > range.lowerBound
        canIncrement = self.value < range.upperBound
        removesOnDecrement = canRemove && !canDecrement
    }
}

/// What a quantity stepper keeps to: its lowest and highest quantities, how far a tap goes, and what taking the last
/// one
/// away does.
struct QuantityStepperRules {
    /// The lowest and highest quantities.
    let range: ClosedRange<Int>
    /// How much each tap adds or takes away: at least 1.
    let step: Int
    /// What taking the last one away does; nil to stop at the lowest quantity.
    let onRemove: (() -> Void)?

    /// Rules within `range`, stepping by `step`, at least 1, and removing with `onRemove`.
    init(range: ClosedRange<Int>, step: Int = 1, onRemove: (() -> Void)? = nil) {
        self.range = range
        self.step = max(step, 1)
        self.onRemove = onRemove
    }

    /// Whether taking the last one away removes the line.
    var canRemove: Bool {
        onRemove != nil
    }

    /// What the stepper can do at `value`.
    func state(at value: Int) -> QuantityStepperState {
        QuantityStepperState(value: value, range: range, canRemove: canRemove)
    }

    /// Runs `action`, asked for from `source`, on `value`: a step within the range, or `onRemove` where a minus at
    /// the lowest quantity removes the line; writing what it did, or the refusal, to `events`.
    func perform(
        _ action: QuantityStepperAction,
        source: InputSource,
        value: Binding<Int>,
        events: QuantityStepperEvents
    ) {
        let state = state(at: value.wrappedValue)
        switch action {
        case .increment:
            guard state.canIncrement else {
                events.atMaximum()
                return
            }
            events.incremented(source: source)
            value.wrappedValue = min(state.value + step, range.upperBound)
        case .decrement where state.removesOnDecrement, .remove:
            guard let onRemove else { return }
            events.removeTapped(source: source)
            onRemove()
        case .decrement:
            guard state.canDecrement else { return }
            events.decremented(source: source)
            value.wrappedValue = max(state.value - step, range.lowerBound)
        }
    }
}

/// The number between a stepper's buttons, or a spinner while the app updates it, as wide as its widest number so
/// the buttons don't move.
private struct QuantityStepperValue: View {
    let value: Int
    let isUpdating: Bool
    let role: TextRole

    var body: some View {
        ZStack {
            Text(value, format: .number)
                .monospacedDigit()
                .textRole(role)
                .lineLimit(1)
                .opacity(isUpdating ? 0 : 1)
            if isUpdating {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }
}

/// What VoiceOver and Voice Control hear of a quantity stepper.
enum QuantityStepperLook {
    /// What VoiceOver hears of the stepper: a group, so its buttons and its number keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the number: "Quantity", with the quantity as its value, adjusted by a swipe up or down,
    /// and a "Remove" action where the app removes the line. Voice Control answers to "Quantity".
    static func valueAccessibility(value: Int, canRemove: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(quantityWords)),
            value: .formatted(value, format: IntegerFormatStyle<Int>.number),
            actions: canRemove ? [removeAction] : [],
            adjustment: ViewAccessibility.Adjustment(
                increment: QuantityStepperAction.increment,
                decrement: QuantityStepperAction.decrement
            ),
            inputLabels: [.kit(quantityWords)]
        )
    }

    /// VoiceOver's "Remove" action, which removes the line.
    static var removeAction: ViewAccessibility.NamedAction {
        ViewAccessibility.NamedAction(.kit(removeWords), runs: QuantityStepperAction.remove)
    }

    /// "Quantity".
    static var quantityWords: LocalizedStringResource {
        LocalizedStringResource(
            "Quantity",
            bundle: #bundle,
            comment: "VoiceOver's name for the number of items in a stepper with minus and plus buttons, as in a cart."
        )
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

    /// "Remove".
    static var removeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Remove",
            bundle: #bundle,
            comment: "The name of a stepper's trash button, and of its action, which removes the line, as from a cart."
        )
    }
}

/// What a quantity stepper writes to the log, under "ui.quantity-stepper": each step and remove a person asks for,
/// a refused step, and each change of the quantity.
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

    /// The quantity changed to `value`, by a person or by the app.
    func changed(_ value: Int) {
        log.debug("changed value=\(value)")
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
