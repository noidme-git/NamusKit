import NamusKitCore
import SwiftUI

/// A titled set of colours or patterns people choose one of, such as the colours a shirt comes in, with the name of
/// the one chosen beside the title.
///
/// Each option is a ``Swatch``: a colour, or a pattern's image the app's ``ImageLoader`` loads. The chosen one shows
/// the swatch's ring, and its name beside the title, "Colour Navy", so the choice never shows by colour alone. One
/// that's out of stock is struck through and heard as unavailable, and can still be chosen, so the app can say when
/// it's back. A tap on the chosen swatch changes nothing. The swatches wrap onto lines from the leading edge, so they
/// mirror in right-to-left languages. With `maximumShown`, the swatches past it wait behind "+3", which shows them all;
/// the chosen one always shows. In the tile style (``SwatchStyle/tile``) each option is a tile, a larger face with its
/// name and own price under it, and a discount badge where it's on sale, and the tiles sit in one row that scrolls,
/// brought at once, with no motion, to show the chosen tile as the picker shows and as the choice changes.
///
/// ```swift
/// SwatchPicker("Colour", options: colours.map {
///     SwatchPicker.Option(id: $0.id, name: Text($0.name), fill: $0.fill, isAvailable: $0.inStock)
/// }, selection: $colour, maximumShown: 8)
/// SwatchPicker(product.colours, selection: $colour)
///     .swatchStyle(.tile)
/// ```
///
/// - States: a swatch chosen; unavailable; more than `maximumShown`, behind "+3"; as tiles, with or without prices,
///   on sale or not, and a pattern's image loading or failed.
/// - Interactions: a tap chooses a swatch; "+3" shows them all; the tiles' row scrolls.
///
/// VoiceOver reads the picker as a container named by its title, and each swatch as a button named by its colour,
/// "Navy, selected" or "Olive, unavailable", a tile by its colour, its price and its discount, "Black, 79,900 Indian
/// rupees, 10 percent off, selected"; Voice Control answers to each name. "+3" goes once it's used, so VoiceOver
/// moves on to the first swatch it showed. Choosing plays the theme's selection haptic. Each swatch takes taps over at
/// least ``HitArea/minimumSize`` and shows the theme's focus ring under a keyboard. Its spacing comes from
/// ``SwatchPickerTokens``, as does a tile's side; each swatch's look from the theme's swatch values.
///
/// It writes to the log under "ui.swatch-picker": at info each swatch a person chooses, by position, and a person
/// showing all; at debug the choice whenever it changes, by position, and a choice that's unavailable. Never a name.
///
/// Don't use it for sizes or other choices in words: that's a ``ChipGroup``.
///
/// - Made of: a ``Swatch`` for each option, in a button, wrapped as a ``FlowStack`` wraps, or a tile of one with its
///   name and an ``OptionPriceLine`` in a row that scrolls, a ``LoadedImage`` for a pattern, a ``Chip`` for "+3", and
///   the title and chosen name in text roles, with a ``TextMarkRoom``.
/// - Used by: ``VariantPicker``, and an app's colour and pattern pickers.
public struct SwatchPicker: View {
    /// One colour or pattern to choose: its identifier, its name, how it's filled, whether it's in stock, and its own
    /// price, and the price it sold at, where it has them.
    public struct Option: Sendable, Equatable, Identifiable {
        /// What tells the option from the others.
        public var id: String
        /// The colour's or pattern's name, such as "Navy": what VoiceOver reads and what shows once it's chosen.
        public var name: Text
        /// The colour, or the pattern's image to load.
        public var fill: SwatchFill
        /// Whether it can be had now; false strikes it through and reads it as unavailable.
        public var isAvailable: Bool
        /// What it costs, where that differs from the product's price; nil where it costs what the product costs. A
        /// tile shows and reads it; a swatch, which shows no words, doesn't.
        public var price: Price?
        /// The price it sold at before, where it's on sale; nil where it isn't. A tile shows the discount from it to
        /// ``price`` as a badge, and reads it. Give only a price it really sold at.
        public var originalPrice: Price?

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: What tells it from the others.
        ///   - name: Its name, such as "Navy".
        ///   - fill: The colour, or the pattern's image to load.
        ///   - isAvailable: Whether it can be had now; true by default.
        ///   - price: What it costs, where that differs from the product's price; none by default.
        ///   - originalPrice: The price it sold at before, where it's on sale; none by default.
        public init(
            id: String,
            name: Text,
            fill: SwatchFill,
            isAvailable: Bool = true,
            price: Price? = nil,
            originalPrice: Price? = nil
        ) {
            self.id = id
            self.name = name
            self.fill = fill
            self.isAvailable = isAvailable
            self.price = price
            self.originalPrice = originalPrice
        }

        /// Its own price, with the price it sold at, as its tile shows it; nil where it costs what the product costs.
        var ownPrice: OptionPrice? {
            price.map { OptionPrice(price: $0, originalPrice: originalPrice) }
        }
    }

    private let title: Text
    private let options: [Option]
    private let selection: Binding<String?>
    private let maximumShown: Int?

    /// Creates a swatch picker titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Colour".
    ///   - options: The colours or patterns, in order.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - maximumShown: How many show until a person asks for all; nil, the default, for all of them.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [Option],
        selection: Binding<String?>,
        maximumShown: Int? = nil
    ) {
        self.init(Text(titleKey), options: options, selection: selection, maximumShown: maximumShown)
    }

    /// Creates a swatch picker titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [Option],
        selection: Binding<String?>,
        maximumShown: Int? = nil
    ) {
        self.init(Text(titleResource), options: options, selection: selection, maximumShown: maximumShown)
    }

    /// Creates a swatch picker titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [Option],
        selection: Binding<String?>,
        maximumShown: Int? = nil
    ) {
        self.init(Text(title), options: options, selection: selection, maximumShown: maximumShown)
    }

    /// Creates a swatch picker titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What's chosen.
    ///   - options: The colours or patterns, in order.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - maximumShown: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ title: Text, options: [Option], selection: Binding<String?>, maximumShown: Int? = nil) {
        self.title = title
        self.options = options
        self.selection = selection
        self.maximumShown = maximumShown
    }

    /// Creates a swatch picker for one way a product varies, such as its colour: titled by the dimension, with an
    /// option for each of its options that has a swatch, available as its stock says, and priced at its own price.
    ///
    /// - Parameters:
    ///   - dimension: What varies, and the options it comes in.
    ///   - selection: The identifier of the chosen option; nil for none.
    ///   - maximumShown: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ dimension: VariantDimension, selection: Binding<String?>, maximumShown: Int? = nil) {
        self.init(
            dimension.title,
            options: SwatchPickerLook.options(of: dimension),
            selection: selection,
            maximumShown: maximumShown
        )
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.swatchStyle) private var style
    @EnvironmentLog private var log
    @State private var isShowingAll = false
    /// The swatch VoiceOver is moved to: the first one "+3" showed, as the chip goes.
    @AccessibilityFocusState private var focusedSwatch: String?

    /// The picker.
    public var body: some View {
        let spacing = theme.components.swatchPicker.spacing(in: theme)
        let chosen = selection.wrappedValue
        let shown = SwatchPickerLook.shown(
            options,
            maximumShown: maximumShown,
            chosen: chosen,
            isShowingAll: isShowingAll
        )
        let header = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall
        )
        VStack(alignment: .leading, spacing: spacing) {
            header {
                title
                    .textRole(.label)
                    .fixedSize(horizontal: false, vertical: true)
                if let name = options.first(where: { $0.id == chosen })?.name {
                    name
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textMarkRoom([.top, .horizontal])
            .viewAccessibility(.hidden)
            if style.isTile {
                // One row of tiles, which scrolls from the leading edge and keeps the chosen tile in view.
                ScrollingChoiceLine(
                    chosen: chosen.map { [$0] } ?? [],
                    order: shown.map(\.element.id),
                    spacing: spacing,
                    alignment: .top
                ) {
                    swatches(shown, chosen: chosen)
                }
            } else {
                FlowLayout(alignment: .leading, spacing: spacing, lineSpacing: spacing) {
                    swatches(shown, chosen: chosen)
                }
            }
        }
        .viewAccessibility(SwatchPickerLook.containerAccessibility(title: title))
        .haptic(.selection, trigger: chosen)
        .onChange(of: chosen) { _, chosen in
            let index = options.firstIndex { $0.id == chosen }
            SwatchPickerEvents(log: log).selection(index: index, isAvailable: index.map { options[$0].isAvailable })
        }
        .onChange(of: isShowingAll) { _, isShowingAll in
            guard isShowingAll else { return }
            focusedSwatch = SwatchPickerLook.firstRevealed(options, maximumShown: maximumShown, chosen: chosen)
        }
    }

    /// The swatches shown, each the button that chooses it, then "+3" where some wait behind it.
    @ViewBuilder
    private func swatches(_ shown: [(offset: Int, element: Option)], chosen: String?) -> some View {
        ForEach(shown, id: \.element.id) { index, option in
            swatchButton(option, at: index, isSelected: option.id == chosen)
                .accessibilityFocused($focusedSwatch, equals: option.id)
        }
        if shown.count < options.count {
            Button {
                SwatchPickerLook.showAll($isShowingAll, motion: theme.motion, events: SwatchPickerEvents(log: log))
            } label: {
                Chip(SwatchPickerLook.overflowText(options.count - shown.count))
            }
            .buttonStyle(MarkButtonStyle(focusShape: ChipToggle.focusShape(in: theme)))
            .viewAccessibility(SwatchPickerLook.overflowAccessibility(options.count - shown.count))
        }
    }

    /// The button that chooses `option`, at `index`, drawn as its swatch or its tile.
    private func swatchButton(_ option: Option, at index: Int, isSelected: Bool) -> some View {
        Button {
            SwatchPickerLook.choose(option, at: index, selection: selection, events: SwatchPickerEvents(log: log))
        } label: {
            if style.isTile {
                SwatchTile(
                    name: option.name,
                    price: option.ownPrice,
                    side: theme.components.swatchPicker.tileSide(in: theme),
                    isSelected: isSelected,
                    isAvailable: option.isAvailable
                ) {
                    SwatchFace(fill: option.fill)
                }
            } else {
                FilledSwatch(fill: option.fill, isSelected: isSelected, isAvailable: option.isAvailable)
            }
        }
        .buttonStyle(MarkButtonStyle(focusShape: SwatchLook<Color>.shape(isTile: style.isTile, corners: theme.corners)))
        .viewAccessibility(
            SwatchPickerLook.accessibility(option, isSelected: isSelected, index: index, readsPrice: style.isTile)
        ) { (_: Int) in
            SwatchPickerLook.choose(option, at: index, selection: selection, events: SwatchPickerEvents(log: log))
        }
    }
}

/// Which swatches a picker shows, what VoiceOver hears of them, and what a tap does.
enum SwatchPickerLook {
    /// The options shown, each with its position in `options`: the first `maximumShown`, and the chosen one where it's
    /// past them, until a person shows all. The chosen one past them keeps its own position, which its button reads
    /// and writes.
    static func shown(
        _ options: [SwatchPicker.Option],
        maximumShown: Int?,
        chosen: String?,
        isShowingAll: Bool
    ) -> [(offset: Int, element: SwatchPicker.Option)] {
        let all = Array(options.enumerated())
        guard let maximumShown, !isShowingAll, options.count > max(maximumShown, 0) else { return all }
        var shown = Array(all.prefix(max(maximumShown, 0)))
        if let chosen, !shown.contains(where: { $0.element.id == chosen }),
           let option = all.first(where: { $0.element.id == chosen }) {
            shown.append(option)
        }
        return shown
    }

    /// The swatch VoiceOver moves to once "+3" shows them all: the first, in order, that wasn't shown, since the chip
    /// that held the focus goes; nil where every swatch showed already.
    static func firstRevealed(_ options: [SwatchPicker.Option], maximumShown: Int?, chosen: String?) -> String? {
        let shownBefore = shown(options, maximumShown: maximumShown, chosen: chosen, isShowingAll: false)
        let shownIDs = Set(shownBefore.map(\.element.id))
        return options.first { !shownIDs.contains($0.id) }?.id
    }

    /// "+3": the chip that counts the swatches not shown yet, in the locale's digits.
    static func overflowText(_ count: Int) -> Text {
        Text(count, format: .number.sign(strategy: .always()))
    }

    /// What VoiceOver hears of the "+3" chip: a button, "Show 3 more".
    static func overflowAccessibility(_ count: Int) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(LocalizedStringResource(
                "Show \(count) more",
                bundle: #bundle,
                comment: "The button after the colours or patterns shown that shows the rest: Show 3 more."
            ))),
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What VoiceOver hears of the picker: a container named by its title, whose swatches keep their own elements.
    static func containerAccessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// The options of `dimension` a swatch picker shows: each one with a swatch, available as its stock says, at its
    /// own price, and the price it sold at where it's on sale.
    static func options(of dimension: VariantDimension) -> [SwatchPicker.Option] {
        dimension.options.compactMap { option in
            option.swatch.map { fill in
                SwatchPicker.Option(
                    id: option.id,
                    name: option.name,
                    fill: fill,
                    isAvailable: option.stock.isAvailable,
                    price: option.price,
                    originalPrice: option.originalPrice
                )
            }
        }
    }

    /// What VoiceOver hears of the swatch for `option`, at `index`: its name, then its price and its discount where it
    /// `readsPrice`, as a tile shows them, "Unavailable" where it's out of stock, "Selected" while it's chosen; Voice
    /// Control answers to its name, and activating it chooses it.
    static func accessibility(
        _ option: SwatchPicker.Option,
        isSelected: Bool,
        index: Int,
        readsPrice: Bool = false
    ) -> ViewAccessibility {
        let price = readsPrice ? option.ownPrice.map(OptionPriceLook.spoken) : nil
        return ViewAccessibility(
            label: .words(.given(price.flatMap { SpokenList.joined([option.name, $0]) } ?? option.name)),
            value: option.isAvailable ? nil : .kit(KitWords.unavailable),
            traits: isSelected ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(index),
            inputLabels: [.given(option.name)],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What a tap on the swatch for `option`, at `index`, does: chooses it, written to `events`; nothing where it's
    /// chosen already.
    static func choose(
        _ option: SwatchPicker.Option,
        at index: Int,
        selection: Binding<String?>,
        events: SwatchPickerEvents
    ) {
        guard selection.wrappedValue != option.id else { return }
        events.chosen(index: index)
        selection.wrappedValue = option.id
    }

    /// What "+3" does: writes it, then shows every swatch in the standard motion of `motion`.
    static func showAll(_ isShowingAll: Binding<Bool>, motion: Theme.MotionStyle, events: SwatchPickerEvents) {
        events.showAll()
        withAnimation(motion.animation(.standard)) {
            isShowingAll.wrappedValue = true
        }
    }
}

#Preview("Swatch picker") {
    @Previewable @State var colour: String? = "navy"
    let options = [
        SwatchPicker.Option(id: "navy", name: Text(verbatim: "Navy"), fill: .color(.blue)),
        SwatchPicker.Option(id: "olive", name: Text(verbatim: "Olive"), fill: .color(.green), isAvailable: false),
        SwatchPicker.Option(id: "rust", name: Text(verbatim: "Rust"), fill: .color(.orange))
    ]
    ThemesPreview {
        SwatchPicker(String("Colour"), options: options, selection: $colour, maximumShown: 2)
            .frame(width: 260)
    }
}
