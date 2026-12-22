import NamusKitCore
import SwiftUI

/// A titled set of chips people choose from: one, or several, such as sizes, interests or filters.
///
/// Each option is a chip toggle, selected with a checkmark while it's chosen, so a choice never shows by colour alone,
/// with the option's count after its title where the app gives one, quieter and in the person's digits: "Navy 12".
/// An option the app marks, such as a review topic with what reviewers felt about it, leads its title with the mark's
/// symbol and is drawn in the mark's tone while it isn't chosen, so the mark never shows by colour alone.
/// Options are ``FilterFacet/Option``s, chosen by the kit's one rule for options: one that stands alone, such as
/// "Any", clears the others, and a disabled one can be cleared but not chosen.
/// With several allowed, a `limit` caps how many: past it a tap is refused with the theme's warning haptic and an
/// announcement, "You can choose up to 5", and "3 of 5" shows beside the title. With one allowed, choosing another
/// moves the choice, and tapping the chosen one clears it. The chips wrap onto lines, or scroll sideways on one line,
/// from the leading edge, so they mirror in right-to-left languages. On one line, a chip that's chosen is scrolled into
/// view as the group shows and as a person or the app chooses it, at once, so a choice past the edge never hides. An
/// accessory after the chips takes what the app adds, such as a "+" chip for a new list. Its title keeps room for the
/// marks its script draws past its lines.
///
/// ```swift
/// ChipGroup("Size", options: sizes.map { FilterFacet.Option(id: $0.id, title: Text($0.name)) }, selection: $size)
/// ChipGroup("Interests", options: interests, selection: $chosen, limit: 5)
/// ChipGroup("Lists", options: lists, selection: $list, layout: .scrolling) {
///     Button { newList() } label: { Chip("New list", systemImage: "plus") }
/// }
/// ```
///
/// VoiceOver reads the group as a container named by its title, and each chip as a toggle, selected while it's chosen,
/// its count after its title, "Navy, 12", and the app's words for its mark after that, "Battery, Mostly positive";
/// Voice Control answers to each chip's title, and each shows the theme's focus ring under a keyboard. Its spacing
/// comes from ``ChipGroupTokens``; each chip's look from ``ChipTokens``.
///
/// It writes to the log under "ui.chip-group": at info each option a person turns on or off, by its position, at
/// debug how many are chosen whenever that changes, and at warning a tap refused at the limit. Never an option's
/// title or identifier. Each chip also writes its own taps under "ui.chip".
///
/// Don't use it for actions, such as "Share" or "Delete": those are buttons. Don't use it for a long list people
/// search, such as countries: that's a list.
///
/// - Made of: ``FilterFacet/Option``s as ``Chip``s drawn by ``ChipToggleStyle``, each with its mark's ``Icon`` and its
///   ``CountText`` where it has them, wrapped as a ``FlowStack`` wraps or in a sideways scroll, and the title and how
///   many are chosen in text roles, with a ``TextMarkRoom`` above and beside them.
/// - Used by: ``FacetSection``, ``VariantPicker``, ``AddressForm``'s label, and an app's filters, preferences and
///   pickers.
///   ``SlotPicker`` draws its days and its windows as two of them.
///   ``BidPanel`` draws its suggested bids as one.
public struct ChipGroup<Accessory: View>: View {
    /// How a chip group lays out its chips.
    public enum Layout: Sendable, Hashable, CaseIterable {
        /// Wrapped onto as many lines as they need.
        case wrapping
        /// On one line that scrolls sideways.
        case scrolling
    }

    private let title: Text
    private let options: [FilterFacet.Option]
    private let selection: OptionSelection<String>
    private let layout: Layout
    private let accessory: Accessory
    private let showsTitle: Bool
    private let unavailable: Set<String>
    private let unavailableWords: LocalizedStringResource?

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a localized
    /// string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Interests".
    ///   - options: The choices, in order.
    ///   - selection: The identifiers of the chosen options.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    ///   - layout: How the chips are laid out: wrapped by default.
    ///   - accessory: What follows the chips, such as a "+" chip.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleKey),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a localized
    /// string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleResource),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a string
    /// shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(title),
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a `Text` you
    /// have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: title,
            options: options,
            selection: .multiple(selection, limit: limit),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a localized
    /// string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Size".
    ///   - options: The choices, in order.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - layout: How the chips are laid out: wrapped by default.
    ///   - accessory: What follows the chips.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleKey),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a localized
    /// string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleResource),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a string shown as
    /// it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(title),
            options: options,
            selection: .single(selection),
            layout: layout,
            accessory: accessory()
        )
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a `Text` you have
    /// formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: title, options: options, selection: .single(selection), layout: layout, accessory: accessory())
    }

    /// Creates a chip group choosing into `selection`.
    ///
    /// - Parameters:
    ///   - showsTitle: Whether it draws its title, and the count beside it, above its chips: `false` under a heading
    ///     that already names it, as a facet's section is. VoiceOver names the group by its title either way.
    ///   - unavailable: The identifiers of the options that can't be had now, such as a variant picker's size that's
    ///     sold out: each is struck through and read as unavailable. An enabled one can still be chosen, as a swatch
    ///     picker's colour can, so the app can say when it's back. None by default.
    ///   - unavailableWords: What each of those says after its struck title, outside the strike, such as a slot
    ///     picker's "Full", read there in place of "Unavailable"; nil, the default, for the strike alone.
    init(
        title: Text,
        options: [FilterFacet.Option],
        selection: OptionSelection<String>,
        layout: Layout,
        accessory: Accessory,
        showsTitle: Bool = true,
        unavailable: Set<String> = [],
        unavailableWords: LocalizedStringResource? = nil
    ) {
        self.title = title
        self.options = options
        self.selection = selection
        self.layout = layout
        self.accessory = accessory
        self.showsTitle = showsTitle
        self.unavailable = unavailable
        self.unavailableWords = unavailableWords
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var refusals = 0

    /// The chip group.
    public var body: some View {
        let metrics = ChipGroupMetrics(theme.components.chipGroup, in: theme)
        let chosen = selection.chosen
        // The title and the count side by side, or stacked at accessibility text sizes, as every such header is.
        let header = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: metrics.spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if showsTitle {
                header {
                    title
                        .textRole(.label)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .viewAccessibility(.hidden)
                    if let limit = selection.limit {
                        ChipGroupLook.count(chosen.count, of: limit)
                            .monospacedDigit()
                            .textRole(.secondary)
                    }
                }
                .textMarkRoom([.top, .horizontal])
            }
            switch layout {
            case .wrapping:
                FlowLayout(alignment: .leading, spacing: metrics.spacing, lineSpacing: metrics.lineSpacing) {
                    chips(chosen: chosen)
                }
            case .scrolling:
                ScrollingChoiceLine(chosen: chosen, order: options.map(\.id), spacing: metrics.spacing) {
                    chips(chosen: chosen)
                }
            }
        }
        .viewAccessibility(ChipGroupLook.accessibility(title: title))
        .haptic(.warning, trigger: refusals)
        .onChange(of: chosen.count) { _, count in
            ChipGroupEvents(log: log).selectionCount(count)
        }
    }

    /// A chip toggle for each option, keyed by its identifier so it keeps its identity and VoiceOver's focus as the
    /// options change, and so a scrolling line can scroll to it, then the accessory. An option that can't be had is
    /// struck through and read as unavailable, or followed by the group's words for that; one with a count shows it
    /// after its title; one the app marks is drawn in the mark's tone and reads its words.
    @ViewBuilder
    private func chips(chosen: Set<String>) -> some View {
        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
            let isUnavailable = unavailable.contains(option.id)
            Toggle(isOn: isOn(option, at: index, chosen: chosen)) {
                ChipGroupOptionLabel(
                    option: option,
                    isUnavailable: isUnavailable,
                    unavailableWords: unavailableWords
                )
            }
            .toggleStyle(ChipToggleStyle(tone: option.mark?.tone))
            .disabled(!ChipGroupLook.isTakingTaps(option, chosen: chosen))
            .viewAccessibility(ChipGroupLook.chipAccessibility(
                isUnavailable: isUnavailable,
                unavailableWords: unavailableWords,
                countedTitle: option.count == nil ? nil : option.title,
                mark: option.mark?.accessibilityLabel
            ))
        }
        accessory
    }

    /// Whether `option`, at `index`, is chosen; setting it chooses or clears it, or refuses past the limit.
    private func isOn(_ option: FilterFacet.Option, at index: Int, chosen: Set<String>) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(option.id) },
            set: { isOn in
                let outcome = selection.toggleChip(
                    option.id,
                    at: index,
                    isOn: isOn,
                    options: options,
                    events: ChipGroupEvents(log: log)
                )
                if case .refused = outcome {
                    refusals += 1
                }
                outcome.announce(in: locale, through: announcer)
            }
        )
    }
}

/// An option's words in its chip: the symbol of the app's mark, where it gives one, then its title, struck through
/// where the option can't be had now and followed by the group's words for that where it gives them, then how many
/// results it has where the app gives a count, quieter than the title and in the person's digits. VoiceOver reads the
/// words as the chip's one label, "Navy, 12", and skips the symbol, whose meaning the app's words say.
private struct ChipGroupOptionLabel: View {
    let option: FilterFacet.Option
    let isUnavailable: Bool
    let unavailableWords: LocalizedStringResource?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChipMetrics(theme.components.chip, in: theme).spacing) {
            if let mark = option.mark {
                Icon(systemImage: mark.systemImage, coloring: .inherited)
            }
            ChipGroupLook.title(of: option, isUnavailable: isUnavailable, unavailableWords: unavailableWords)
            if let count = option.count {
                CountText(count)
                    .textLook(ChipGroupLook.countLook(in: theme))
            }
        }
    }
}

#Preview("Chip group") {
    @Previewable @State var chosen: Set<String> = ["Jazz"]
    @Previewable @State var size: String? = "M"
    let interests = ["Hiking", "Jazz", "Cooking", "Travel"].map {
        FilterFacet.Option(id: $0, title: Text(verbatim: $0))
    }
    let sizes = [("S", 12), ("M", 40), ("L", 7)].map { size, count in
        FilterFacet.Option(id: size, title: Text(verbatim: size), count: count)
    }
    ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            ChipGroup(String("Interests"), options: interests, selection: $chosen, limit: 2)
            ChipGroup(String("Size"), options: sizes, selection: $size, layout: .scrolling)
        }
        .frame(width: 240)
    }
}
