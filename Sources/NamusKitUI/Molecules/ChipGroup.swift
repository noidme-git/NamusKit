import Accessibility
import NamusKitCore
import SwiftUI

/// A titled set of chips people choose from: one, or several, such as sizes, interests or filters.
///
/// Each option is a chip toggle, selected with a checkmark while it's chosen, so a choice never shows by colour alone.
/// Options are ``FilterFacet/Option``s, chosen by the kit's one rule for options: one that stands alone, such as
/// "Any", clears the others, and a disabled one can be cleared but not chosen.
/// With several allowed, a `limit` caps how many: past it a tap is refused with the theme's warning haptic and an
/// announcement, "You can choose up to 5", and "3 of 5" shows beside the title. With one allowed, choosing another
/// moves the choice, and tapping the chosen one clears it. The chips wrap onto lines, or scroll sideways on one line,
/// from the leading edge, so they mirror in right-to-left languages. An accessory after the chips takes what the app
/// adds, such as a "+" chip for a new list.
///
/// ```swift
/// ChipGroup("Size", options: sizes.map { FilterFacet.Option(id: $0.id, title: Text($0.name)) }, selection: $size)
/// ChipGroup("Interests", options: interests, selection: $chosen, limit: 5)
/// ChipGroup("Lists", options: lists, selection: $list, layout: .scrolling) {
///     Button { newList() } label: { Chip("New list", systemImage: "plus") }
/// }
/// ```
///
/// VoiceOver reads the group as a container named by its title, and each chip as a toggle, selected while it's
/// chosen; Voice Control answers to each chip's title, and each shows the theme's focus ring under a keyboard. Its
/// spacing comes from ``ChipGroupTokens``; each chip's look from ``ChipTokens``.
///
/// It writes to the log under "ui.chip-group": at info each option a person turns on or off, by its position, at
/// debug how many are chosen whenever that changes, and at warning a tap refused at the limit. Never an option's
/// title or identifier. Each chip also writes its own taps under "ui.chip".
///
/// Don't use it for actions, such as "Share" or "Delete": those are buttons. Don't use it for a long list people
/// search, such as countries: that's a list.
///
/// - Made of: ``FilterFacet/Option``s as ``Chip``s drawn by ``ChipToggleStyle``, wrapped as a ``FlowStack`` wraps or in a sideways scroll, and the
///   title and count in text roles.
/// - Used by: an app's filters, preferences and pickers.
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
    private let selection: ChipGroupSelection
    private let layout: Layout
    private let accessory: Accessory

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a localized string from the app's main bundle.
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
        self.init(title: Text(titleKey), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: Text(titleResource), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: Text(title), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which several may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: title, options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a localized string from the app's main bundle.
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
        self.init(title: Text(titleKey), options: options, selection: .single(selection), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: Text(titleResource), options: options, selection: .single(selection), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: Text(title), options: options, selection: .single(selection), layout: layout, accessory: accessory())
    }

    /// Creates a chip group, with an accessory after its chips, of which one may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(title: title, options: options, selection: .single(selection), layout: layout, accessory: accessory())
    }

    init(title: Text, options: [FilterFacet.Option], selection: ChipGroupSelection, layout: Layout, accessory: Accessory) {
        self.title = title
        self.options = options
        self.selection = selection
        self.layout = layout
        self.accessory = accessory
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @State private var refusals = 0

    /// The chip group.
    public var body: some View {
        let metrics = ChipGroupMetrics(theme.components.chipGroup, in: theme)
        let chosen = selection.chosen
        VStack(alignment: .leading, spacing: metrics.spacing) {
            HStack(alignment: .firstTextBaseline, spacing: metrics.spacing) {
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
            switch layout {
            case .wrapping:
                FlowLayout(alignment: .leading, spacing: metrics.spacing, lineSpacing: metrics.lineSpacing) {
                    chips(chosen: chosen)
                }
            case .scrolling:
                ScrollView(.horizontal) {
                    HStack(spacing: metrics.spacing) {
                        chips(chosen: chosen)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .viewAccessibility(ChipGroupLook.accessibility(title: title))
        .haptic(.warning, trigger: refusals)
        .onChange(of: chosen.count) { _, count in
            ChipGroupEvents(log: log).selectionCount(count)
        }
    }

    /// A chip toggle for each option, then the accessory.
    @ViewBuilder
    private func chips(chosen: Set<String>) -> some View {
        ForEach(options.indices, id: \.self) { index in
            Toggle(isOn: isOn(index, chosen: chosen)) {
                options[index].title
            }
            .toggleStyle(.chip)
            .disabled(!options[index].isEnabled)
        }
        accessory
    }

    /// Whether the option at `index` is chosen; setting it chooses or clears it, or refuses past the limit.
    private func isOn(_ index: Int, chosen: Set<String>) -> Binding<Bool> {
        let id = options[index].id
        return Binding(
            get: { chosen.contains(id) },
            set: { isOn in
                let outcome = selection.set(
                    id,
                    isOn: isOn,
                    options: options,
                    events: ChipGroupEvents(log: log),
                    index: index
                )
                if case .refused(let limit) = outcome {
                    refusals += 1
                    ChipGroupLook.announceRefusal(limit: limit, locale: locale)
                }
            }
        )
    }
}

extension ChipGroup where Accessory == EmptyView {
    /// Creates a chip group of which several may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Interests".
    ///   - options: The choices, in order.
    ///   - selection: The identifiers of the chosen options.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    ///   - layout: How the chips are laid out: wrapped by default.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(titleKey), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which several may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(titleResource), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which several may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(title), options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which several may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil,
        layout: Layout = .wrapping
    ) {
        self.init(title: title, options: options, selection: .multiple(selection, limit: limit), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which one may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Size".
    ///   - options: The choices, in order.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - layout: How the chips are laid out: wrapped by default.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(titleKey), options: options, selection: .single(selection), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which one may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(titleResource), options: options, selection: .single(selection), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which one may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(title: Text(title), options: options, selection: .single(selection), layout: layout, accessory: EmptyView())
    }

    /// Creates a chip group of which one may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<String?>,
        layout: Layout = .wrapping
    ) {
        self.init(title: title, options: options, selection: .single(selection), layout: layout, accessory: EmptyView())
    }
}

/// What a chip group chooses: several, up to a limit, or one.
enum ChipGroupSelection {
    /// Several options, up to `limit` where there is one.
    case multiple(Binding<Set<String>>, limit: Int?)
    /// One option, or none.
    case single(Binding<String?>)

    /// What happened to a tap on an option.
    enum Outcome: Equatable {
        /// The option was chosen or cleared.
        case changed
        /// Nothing changed: it was already as asked.
        case unchanged
        /// The option wasn't chosen: `limit` are already.
        case refused(limit: Int)
    }

    /// The identifiers chosen now.
    var chosen: Set<String> {
        switch self {
        case .multiple(let set, _): set.wrappedValue
        case .single(let one): one.wrappedValue.map { [$0] } ?? []
        }
    }

    /// How many may be chosen at most; nil for any number, or where one is chosen.
    var limit: Int? {
        if case .multiple(_, let limit) = self { limit.map { max($0, 0) } } else { nil }
    }

    /// Chooses the option `id` of `options`, at `index`, or clears it, as `isOn` says, by the one rule for choosing
    /// among options (``FilterFacet/Option/chosen(afterToggling:in:options:allowsMultiple:)``): refused past the limit.
    /// Writes what a person did, or the refusal, to `events`.
    @discardableResult
    func set(
        _ id: String,
        isOn: Bool,
        options: [FilterFacet.Option],
        events: ChipGroupEvents,
        index: Int
    ) -> Outcome {
        let before = chosen
        guard before.contains(id) != isOn,
              let after = FilterFacet.Option.chosen(
                  afterToggling: id,
                  in: before,
                  options: options,
                  allowsMultiple: allowsMultiple
              )
        else { return .unchanged }
        if let limit, after.count > before.count, after.count > limit {
            events.limitReached(limit)
            return .refused(limit: limit)
        }
        events.toggled(index: index, isOn: isOn)
        switch self {
        case .multiple(let set, _): set.wrappedValue = after
        case .single(let one): one.wrappedValue = after.first
        }
        return .changed
    }

    /// Whether several options may be chosen.
    var allowsMultiple: Bool {
        if case .multiple = self { true } else { false }
    }
}

/// What a chip group shows of its limit, and what VoiceOver hears of it.
enum ChipGroupLook {
    /// What VoiceOver hears of the group: a container named by its title, whose chips keep their own elements.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// "3 of 5": how many are chosen of the most that may be.
    static func count(_ chosen: Int, of limit: Int) -> Text {
        Text(
            "\(Text(chosen, format: .number)) of \(Text(limit, format: .number))",
            bundle: #bundle,
            comment: "How many options are chosen of the most that may be, beside a group of chips: 3 of 5."
        )
    }

    /// Tells VoiceOver that an option wasn't chosen because `limit` are already: "You can choose up to 3", in
    /// `locale`, through `announce`, which posts an accessibility announcement unless a test gives its own.
    static func announceRefusal(
        limit: Int,
        locale: Locale,
        announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) {
        var words = limitWords(limit)
        words.locale = locale
        announce(String(localized: words))
    }

    /// "You can choose up to 5": what VoiceOver announces when a tap past the limit is refused.
    static func limitWords(_ limit: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "You can choose up to \(limit)",
            bundle: #bundle,
            comment: "Announced when someone tries to choose more options than a group of chips allows."
        )
    }
}

/// What a chip group writes to the log, under "ui.chip-group": each option a person turns on or off, by position, how
/// many are chosen, and a tap refused at the limit. Never an option's title or identifier.
struct ChipGroupEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.chip-group"

    /// Events written to `log`, under the chip group's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person turned the option at `index` on or off.
    func toggled(index: Int, isOn: Bool) {
        log.info("toggled index=\(index) isOn=\(isOn)")
    }

    /// How many are chosen changed to `count`, by a person or by the app.
    func selectionCount(_ count: Int) {
        log.debug("selection count=\(count)")
    }

    /// A tap was refused: `limit` are already chosen.
    func limitReached(_ limit: Int) {
        log.warning("limitReached limit=\(limit)")
    }
}

/// A chip group's spacing where it's drawn: its tokens over the theme's.
struct ChipGroupMetrics: Hashable {
    /// The space between chips on a line, and under the title.
    let spacing: CGFloat
    /// The space between lines of chips.
    let lineSpacing: CGFloat

    /// The metrics of a chip group with `tokens` in `theme`.
    init(_ tokens: ChipGroupTokens, in theme: ResolvedTheme) {
        let scale = theme.density.scale
        spacing = TokenSafety.length(tokens.spacing.map { ($0 * scale).rounded() } ?? theme.spacing.small)
        lineSpacing = TokenSafety.length(tokens.lineSpacing.map { ($0 * scale).rounded() } ?? spacing)
    }
}

#Preview("Chip group") {
    @Previewable @State var chosen: Set<String> = ["Jazz"]
    @Previewable @State var size: String? = "M"
    let interests = ["Hiking", "Jazz", "Cooking", "Travel"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    let sizes = ["S", "M", "L"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            ChipGroup(String("Interests"), options: interests, selection: $chosen, limit: 2)
            ChipGroup(String("Size"), options: sizes, selection: $size, layout: .scrolling)
        }
        .frame(width: 240)
    }
}
