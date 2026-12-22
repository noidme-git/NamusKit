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
/// it. With ``expandedContent(_:)``, a chosen row opens the app's content under itself, such as the apps to pay from
/// or a card's security code, and closes it as another row is chosen.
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
/// - States: a row chosen or not; disabled, with its reason; chosen with its content open under it, or with none to
///   open; loading, through `skeleton(_:)`.
/// - Interactions: a tap on a row chooses it, or clears it where several may be chosen.
///
/// VoiceOver reads the group as a container named by its title, and each row as one button, its content then its
/// reason, heard as selected while it's chosen and dimmed while it can't be chosen. A chosen row with content open
/// under it reads "Expanded", and a person's choice of it moves VoiceOver into the content. Each row shows the theme's
/// focus ring under a keyboard and takes taps across its whole width, at least the theme's row height tall. Its
/// spacing comes from ``ChoiceGroupTokens``.
///
/// It writes to the log under "ui.choice-group": at info each row a person chooses or clears, by its position; at
/// debug the selection whenever it changes, as the chosen identifier redacted, or how many where several may be
/// chosen, each disabled row as it shows, and each row whose content opens under it, by its position. Never a row's
/// words, its reason, its content or an identifier in the clear.
///
/// Don't use it for a short choice that fits on chips, such as a size: that's a ``ChipGroup``. Don't use it for a
/// long list people search, such as countries: that's a list with search.
///
/// - Made of: a ``ChoiceRow`` for each option, each a button with a ``SelectionMark`` and the app's content, with the
///   app's accessory after it where it gives one and, under a chosen row, the app's content in a
///   ``ChoiceRowExpansion``; the rows between ``Separator``s on the card `surface(_:)`, under the title in a text
///   role, with a ``TextMarkRoom``.
/// - Used by: ``FacetSection``, ``InstallmentPlanPicker``'s plans, ``ReportForm``'s reasons,
///   ``LocationPicker``'s saved addresses, and an app's payment,
///   delivery slot, address and report pickers, and its returns and cancellations, a ``CartRow`` for each line.
public struct ChoiceGroup<Option: Identifiable, Row: View, Accessory: View, Expansion: View>: View {
    private let title: Text
    private let options: [Option]
    private let selection: OptionSelection<Option.ID>
    private let disabledReason: (Option) -> Text?
    private let row: (Option) -> Row
    private let showsTitle: Bool
    /// What follows each option's row, outside its button; nil for nothing.
    private let accessory: ((Option) -> Accessory)?
    /// What opens under each chosen option's row, nil for an option with nothing to open; nil where no row opens.
    private let expansion: ((Option) -> Expansion?)?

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
    ) where Accessory == EmptyView, Expansion == EmptyView {
        self.init(
            title: title,
            options: options,
            selection: selection,
            row: row,
            disabledReason: disabledReason,
            showsTitle: showsTitle,
            accessory: nil,
            expansion: nil
        )
    }

    /// Creates a group choosing into `selection`, with `accessory`, where there is one, after each row's button, and
    /// `expansion`, where there is one, under each chosen row.
    private init(
        title: Text,
        options: [Option],
        selection: OptionSelection<Option.ID>,
        row: @escaping (Option) -> Row,
        disabledReason: @escaping (Option) -> Text?,
        showsTitle: Bool,
        accessory: ((Option) -> Accessory)?,
        expansion: ((Option) -> Expansion?)?
    ) {
        self.title = title
        self.options = options
        self.selection = selection
        self.disabledReason = disabledReason
        self.row = row
        self.showsTitle = showsTitle
        self.accessory = accessory
        self.expansion = expansion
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
    ) -> ChoiceGroup<Option, Row, RowAccessory, Expansion> where Accessory == EmptyView {
        ChoiceGroup<Option, Row, RowAccessory, Expansion>(
            title: title,
            options: options,
            selection: selection,
            row: row,
            disabledReason: disabledReason,
            showsTitle: showsTitle,
            accessory: accessory,
            expansion: expansion
        )
    }

    /// This group with `content` under each chosen row, such as the apps to pay from under UPI, or a card's security
    /// code under the card: it opens as the row is chosen and closes as another is, in the theme's standard motion, as
    /// a disclosure's content does. Only the group's rows move, and only as what's open under them changes: a choice
    /// between rows with nothing to open moves nothing, and nothing of the app's that reads the selection moves with
    /// it. It sits outside the button that chooses the row, so its own controls take their own taps, and lines up with
    /// the row's content. A row that can't be chosen opens nothing, even where the app chose it.
    ///
    /// VoiceOver hears the row as expanded while its content shows, and a person's choice of the row moves VoiceOver
    /// into the content, a group read in its own order.
    ///
    /// ```swift
    /// ChoiceGroup("Pay with", options: methods, selection: $methodID) { method in
    ///     PaymentMethodRow(Text(method.name), logo: Image(method.logoName))
    /// }
    /// .expandedContent { method in
    ///     method.needsDetails ? PaymentDetails(method) : nil
    /// }
    /// ```
    ///
    /// - Parameter content: What opens under an option's row while it's chosen, such as a list or a field; nil for an
    ///   option with nothing to open, whose row reads and draws as it would without.
    public func expandedContent<Content: View>(
        _ content: @escaping (Option) -> Content?
    ) -> ChoiceGroup<Option, Row, Accessory, Content> where Expansion == EmptyView {
        ChoiceGroup<Option, Row, Accessory, Content>(
            title: title,
            options: options,
            selection: selection,
            row: row,
            disabledReason: disabledReason,
            showsTitle: showsTitle,
            accessory: accessory,
            expansion: content
        )
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The chosen row whose content VoiceOver reads, once a person's choice opened it.
    @AccessibilityFocusState private var readingContent: Option.ID?
    /// The row a person just chose whose content is opening: VoiceOver moves into the content as it shows.
    @State private var movesReadingTo: Option.ID?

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
            // The content opens and closes in the theme's standard motion, as a disclosure's does: the rows alone,
            // and only as what's open changes, never the app's views that read the selection.
            .animation(theme.motion.animation(.standard), value: openRows(chosen: chosen))
            .surface(.card)
        }
        .viewAccessibility(ChoiceGroupLook.accessibility(title: title))
        .onChange(of: chosen) { _, chosen in
            ChoiceGroupEvents(log: log).selection(chosen, allowsMultiple: selection.allowsMultiple)
        }
    }

    /// The row for `option`, at `index`: its content, its mark and its reason, choosing it by the group's rule, and
    /// the content it opens under itself while it's chosen and can be.
    private func choiceRow(
        _ option: Option,
        at index: Int,
        isSelected: Bool,
        metrics: ChoiceGroupMetrics
    ) -> some View {
        let reason = disabledReason(option)
        let style: SelectionMark.Style = selection.allowsMultiple ? .multiple : .single
        let opened = isSelected && reason == nil ? expansion?(option) : nil
        return VStack(alignment: .leading, spacing: 0) {
            ChoiceRow(
                isSelected: isSelected,
                style: style,
                disabledReason: reason,
                isTakingTaps: ChoiceRowLook.isTakingTaps(
                    isEnabled: reason == nil,
                    isSelected: isSelected,
                    allowsMultiple: selection.allowsMultiple
                ),
                isExpanded: opened != nil,
                index: index,
                padding: metrics.padding,
                spacing: metrics.spacing,
                accessory: accessory?(option)
            ) {
                choose(option, at: index)
            } content: {
                row(option)
            }
            if let opened {
                ChoiceRowExpansion(style: style, padding: metrics.padding, spacing: metrics.spacing) {
                    opened
                }
                .viewAccessibility(DisclosureRowLook.contentAccessibility)
                .accessibilityFocused($readingContent, equals: option.id)
                .onAppear {
                    ChoiceGroupEvents(log: log).expanded(index: index)
                    // A person chose the row: VoiceOver follows them into what it opened.
                    if movesReadingTo == option.id {
                        movesReadingTo = nil
                        readingContent = option.id
                    }
                }
                .motionTransition(.opacity)
            }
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

    /// The rows whose content shows under them with `chosen` chosen: none where no row opens.
    private func openRows(chosen: Set<Option.ID>) -> [Option.ID] {
        guard let expansion else { return [] }
        return ChoiceGroupLook.openRows(options, chosen: chosen) { option in
            disabledReason(option) == nil && expansion(option) != nil
        }
    }

    /// Chooses `option`, at `index`, by the group's rule, keeping a row whose content opens so VoiceOver moves into it.
    private func choose(_ option: Option, at index: Int) {
        let choices = options.map { ChoiceGroupOption(id: $0.id, isEnabled: disabledReason($0) == nil) }
        let events = ChoiceGroupEvents(log: log)
        let outcome = ChoiceGroupLook.choose(
            option.id,
            at: index,
            selection: selection,
            options: choices,
            events: events
        )
        guard let expansion else { return }
        movesReadingTo = ChoiceGroupLook.reading(
            option.id,
            after: outcome,
            opens: expansion(option) != nil,
            selection: selection
        )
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
