import NamusKitCore
import SwiftUI

/// A titled list of rows people choose from: one, such as how to pay or which delivery slot, or several, such as the
/// reasons for a report.
///
/// The app passes its own options, as values, and draws each row's content, such as a ``PaymentMethodRow``; the group
/// draws everything about choosing: a ``SelectionMark`` at each row's leading edge, round where one is chosen and
/// square where several are, the tap, and why a row can't be chosen. Rows are chosen by the kit's one rule for
/// options: with one allowed, a tap moves the choice, and a tap on the chosen row keeps it, as a radio button does;
/// with several, a tap chooses or clears its row. A row the app gives a reason for is disabled: it's dimmed, all but
/// its reason, which shows under its content, and it can't be chosen, though with several allowed a person can clear
/// it. The rows sit on one card, divided by separators, and mirror in right-to-left languages. With
/// ``rowAccessory(_:)``, each row ends in the app's accessory, such as an Edit button, outside the button that chooses
/// it.
///
/// ```swift
/// ChoiceGroup("Pay with", options: methods, selection: $methodID) { method in
///     PaymentMethodRow(Text(method.name), logo: Image(method.logoName), fee: method.fee)
/// } disabledReason: { method in
///     method.isAvailable ? nil : Text("Not available for this order")
/// }
/// ```
///
/// While the app loads its options, show the group with ``SwiftUICore/View/skeleton(_:)``.
///
/// - States: a row chosen or not; disabled, with its reason; loading, through `skeleton(_:)`.
/// - Interactions: a tap on a row chooses it, or clears it where several may be chosen.
///
/// VoiceOver reads the group as a container named by its title, and each row as one button, its content then its
/// reason, heard as selected while it's chosen and dimmed while it can't be chosen. Each row shows the theme's focus
/// ring under a keyboard and takes taps across its whole width, at least the theme's row height tall. Its spacing
/// comes from ``ChoiceGroupTokens``.
///
/// It writes to the log under "ui.choice-group": at info each row a person chooses or clears, by its position; at
/// debug the selection whenever it changes, as the chosen identifier redacted, or how many where several may be
/// chosen, and each disabled row as it shows, by its position. Never a row's words, its reason or an identifier in
/// the clear.
///
/// Don't use it for a short choice that fits on chips, such as a size: that's a ``ChipGroup``. Don't use it for a
/// long list people search, such as countries: that's a list with search.
///
/// - Made of: a ``ChoiceRow`` for each option, each a button with a ``SelectionMark`` and the app's content, and the
///   app's accessory after it where it gives one, between ``Separator``s on the card `surface(_:)`, under the title in
///   a text role, with a ``TextMarkRoom``.
/// - Used by: ``FacetSection``, ``ReportForm``'s reasons, and an app's payment, delivery slot, address and report
///   pickers.
public struct ChoiceGroup<Option: Identifiable, Row: View, Accessory: View>: View {
    private let title: Text
    private let options: [Option]
    private let selection: OptionSelection<Option.ID>
    private let disabledReason: (Option) -> Text?
    private let row: (Option) -> Row
    private let showsTitle: Bool
    /// What follows each option's row, outside its button; nil for nothing.
    private let accessory: ((Option) -> Accessory)?

    /// Creates a group of which one row may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Pay with".
    ///   - options: The app's options, in order, one row each.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - row: The content of an option's row.
    ///   - disabledReason: Why an option can't be chosen now, such as "Not available for this order"; nil, the default
    ///     for every option, where it can be.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(titleKey), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(titleResource), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(title), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which one row may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [Option],
        selection: Binding<Option.ID?>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(
            title: title,
            options: options,
            selection: .single(selection),
            row: row,
            disabledReason: disabledReason
        )
    }

    /// Creates a group of which several rows may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "What's wrong?".
    ///   - options: The app's options, in order, one row each.
    ///   - selection: The identifiers of the chosen options.
    ///   - row: The content of an option's row.
    ///   - disabledReason: Why an option can't be chosen now; nil, the default for every option, where it can be.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(titleKey), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(titleResource), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(Text(title), options: options, selection: selection, row: row, disabledReason: disabledReason)
    }

    /// Creates a group of which several rows may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [Option],
        selection: Binding<Set<Option.ID>>,
        @ViewBuilder row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text? = { _ in nil }
    ) where Accessory == EmptyView {
        self.init(
            title: title,
            options: options,
            selection: .multiple(selection, limit: nil),
            row: row,
            disabledReason: disabledReason
        )
    }

    /// Creates a group choosing into `selection`.
    ///
    /// - Parameter showsTitle: Whether it draws its title above its rows: `false` under a heading that already names
    ///   it, as a facet's section is. VoiceOver names the group by its title either way.
    init(
        title: Text,
        options: [Option],
        selection: OptionSelection<Option.ID>,
        row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text?,
        showsTitle: Bool = true
    ) where Accessory == EmptyView {
        self.init(
            title: title,
            options: options,
            selection: selection,
            row: row,
            disabledReason: disabledReason,
            showsTitle: showsTitle,
            accessory: nil
        )
    }

    /// Creates a group choosing into `selection`, with `accessory`, where there is one, after each row's button.
    private init(
        title: Text,
        options: [Option],
        selection: OptionSelection<Option.ID>,
        row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text?,
        showsTitle: Bool,
        accessory: ((Option) -> Accessory)?
    ) {
        self.title = title
        self.options = options
        self.selection = selection
        self.disabledReason = disabledReason
        self.row = row
        self.showsTitle = showsTitle
        self.accessory = accessory
    }

    /// This group with `accessory` after each row, outside the button that chooses it, such as an Edit button beside a
    /// saved address: a tap on it is its own, never a choice, and VoiceOver reads it as its own element after the row.
    ///
    /// ```swift
    /// ChoiceGroup("Deliver to", options: addresses, selection: $addressID) { address in
    ///     AddressCard(address)
    /// } disabledReason: { address in
    ///     delivers(to: address) ? nil : Text("Doesn't deliver here")
    /// }
    /// .rowAccessory { address in
    ///     IconButton("Edit", systemImage: "pencil") { editing = address }
    /// }
    /// ```
    ///
    /// - Parameter accessory: What follows an option's row, such as an ``IconButton`` or a `Menu`.
    public func rowAccessory<RowAccessory: View>(
        @ViewBuilder _ accessory: @escaping (Option) -> RowAccessory
    ) -> ChoiceGroup<Option, Row, RowAccessory> where Accessory == EmptyView {
        ChoiceGroup<Option, Row, RowAccessory>(
            title: title,
            options: options,
            selection: selection,
            row: row,
            disabledReason: disabledReason,
            showsTitle: showsTitle,
            accessory: accessory
        )
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The group.
    public var body: some View {
        let metrics = ChoiceGroupMetrics(theme.components.choiceGroup, in: theme)
        let chosen = selection.chosen
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if showsTitle {
                title
                    .textRole(.label)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textMarkRoom([.top, .horizontal])
                    .viewAccessibility(.hidden)
            }
            VStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    if index > 0 {
                        Separator()
                    }
                    choiceRow(option, at: index, isSelected: chosen.contains(option.id), metrics: metrics)
                }
            }
            .surface(.card)
        }
        .viewAccessibility(ChoiceGroupLook.accessibility(title: title))
        .onChange(of: chosen) { _, chosen in
            ChoiceGroupEvents(log: log).selection(chosen, allowsMultiple: selection.allowsMultiple)
        }
    }

    /// The row for `option`, at `index`: its content, its mark and its reason, choosing it by the group's rule.
    private func choiceRow(
        _ option: Option,
        at index: Int,
        isSelected: Bool,
        metrics: ChoiceGroupMetrics
    ) -> some View {
        let reason = disabledReason(option)
        return ChoiceRow(
            isSelected: isSelected,
            style: selection.allowsMultiple ? .multiple : .single,
            disabledReason: reason,
            isTakingTaps: ChoiceRowLook.isTakingTaps(
                isEnabled: reason == nil,
                isSelected: isSelected,
                allowsMultiple: selection.allowsMultiple
            ),
            index: index,
            padding: metrics.padding,
            spacing: metrics.spacing,
            accessory: accessory?(option)
        ) {
            ChoiceGroupLook.choose(
                option.id,
                at: index,
                selection: selection,
                options: options.map { ChoiceGroupOption(id: $0.id, isEnabled: disabledReason($0) == nil) },
                events: ChoiceGroupEvents(log: log)
            )
        } content: {
            row(option)
        }
        .onAppear {
            if reason != nil {
                ChoiceGroupEvents(log: log).disabledShown(index: index)
            }
        }
        .onChange(of: reason == nil) { _, isEnabled in
            if !isEnabled {
                ChoiceGroupEvents(log: log).disabledShown(index: index)
            }
        }
    }
}

/// One of a choice group's options, as the kit's one rule for choosing among options sees it: a row stands alone
/// never, and can be chosen while the app gives no reason it can't.
struct ChoiceGroupOption<ID: Hashable>: ChoosableOption {
    let id: ID
    let isEnabled: Bool

    var isExclusive: Bool {
        false
    }
}

/// What a choice group's taps do, and what VoiceOver hears of it.
enum ChoiceGroupLook {
    /// What VoiceOver hears of the group: a container named by its title, whose rows keep their own elements.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// What a tap on the row for option `id`, at `index`, does: where one may be chosen, chooses it; where several,
    /// chooses or clears it; by the one rule for choosing among `options`. Writes what a person did to `events`.
    @discardableResult
    static func choose<ID: Hashable>(
        _ id: ID,
        at index: Int,
        selection: OptionSelection<ID>,
        options: [ChoiceGroupOption<ID>],
        events: ChoiceGroupEvents
    ) -> OptionSelection<ID>.Outcome {
        let isOn = !selection.allowsMultiple || !selection.chosen.contains(id)
        let outcome = selection.set(id, isOn: isOn, options: options)
        if outcome == .changed {
            if isOn {
                events.chosen(index: index)
            } else {
                events.cleared(index: index)
            }
        }
        return outcome
    }
}

/// A choice group's spacing where it's drawn: its tokens over the theme's.
struct ChoiceGroupMetrics: Hashable {
    /// The space under the title, and between each row's mark and its content.
    let spacing: CGFloat
    /// The space around each row's content, inside the card.
    let padding: CGFloat

    /// The metrics of a choice group with `tokens` in `theme`.
    init(_ tokens: ChoiceGroupTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
    }
}

#Preview("Choice group") {
    struct Slot: Identifiable {
        let id: String
        let isFull: Bool
    }
    @Previewable @State var slot: String? = "morning"
    @Previewable @State var reasons: Set<String> = ["spam"]
    let slots = [Slot(id: "morning", isFull: false), Slot(id: "evening", isFull: true)]
    let topics = [Slot(id: "spam", isFull: false), Slot(id: "abuse", isFull: false)]
    return ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            ChoiceGroup(String("Delivery slot"), options: slots, selection: $slot) { slot in
                Text(verbatim: slot.id)
            } disabledReason: { slot in
                slot.isFull ? Text(verbatim: "Full") : nil
            }
            ChoiceGroup(String("What's wrong?"), options: topics, selection: $reasons) { topic in
                Text(verbatim: topic.id)
            }
        }
        .frame(width: 280)
    }
}
