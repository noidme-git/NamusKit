import NamusKitCore
import SwiftUI

extension Theme {
    /// Values that change one kind of component without a theme of its own: every chip, every icon button, every
    /// bubble, in the whole app or in one part of it.
    ///
    /// Each component has a tokens type whose values are all optional: nil keeps the theme's own, worked out where the
    /// component is drawn. Set them on a theme for the whole app, or on one part of it with
    /// `componentTokens(_:_:)`:
    ///
    /// ```swift
    /// var components = Theme.Components()
    /// components.chip = ChipTokens(shape: .roundedRectangle, selectedTone: .success)
    /// let theme = Theme(brand: brand, components: components)
    ///
    /// FilterBar()
    ///     .componentTokens(\.chip, ChipTokens(padding: Theme.ControlPadding(vertical: 4, horizontal: 10)))
    /// ```
    ///
    /// A component's look comes from three layers, each over the one before, value by value: the theme's standard
    /// tokens, then the theme's components, then the overrides of the part of the app it's drawn in, the nearest
    /// last. The kit's accessibility rules come after all three, in one place, so no override breaks them: taps count
    /// over at least ``HitArea/minimumSize``, people act on nothing without the theme's edge for it (at least thin with
    /// Increase Contrast), Reduce Transparency turns any material solid, and motion goes through the theme's
    /// ``MotionStyle``. Overrides are values, not code: a theme's are compared with it, can be exported as design
    /// tokens, and give their colours as a ``Tone``, never as a colour, so ``verify(overrides:)`` checks that they
    /// read: a theme's own alone, a part of the app's when it passes them as the overrides.
    ///
    /// The tokens of more components follow the same pattern as they're added, at the end. Tokens are design decisions
    /// below every level of component, so this registry holds a molecule's or an organism's as well as an atom's, and
    /// names the component each styles, without using it.
    public struct Components: Sendable, Hashable {
        /// How chips look: ``Chip`` and ``ChipToggleStyle``.
        public var chip: ChipTokens
        /// How icon buttons look: ``IconButton``.
        public var iconButton: IconButtonTokens
        /// How message bubbles are shaped: ``BubbleShape``.
        public var bubble: BubbleTokens
        /// How rating pickers look: ``RatingPicker``.
        public var ratingPicker: RatingPickerTokens
        /// How page indicators look: ``PageIndicator``.
        public var pageIndicator: PageIndicatorTokens
        /// How tag lists mark highlighted tags: ``TagList``.
        public var tagList: TagListTokens
        /// How countdowns look: ``Countdown``.
        public var countdown: CountdownTokens
        /// How step bars look: ``StepProgress``.
        public var stepProgress: StepProgressTokens
        /// How status timelines look: ``StatusTimeline``.
        public var statusTimeline: StatusTimelineTokens
        /// How section headers look: ``SectionHeader``.
        public var sectionHeader: SectionHeaderTokens
        /// How expandable text looks: ``ExpandableText``.
        public var expandableText: ExpandableTextTokens
        /// How fact rows look: ``FactRow``.
        public var factRow: FactRowTokens
        /// How price labels look: ``PriceLabel``.
        public var priceLabel: PriceLabelTokens
        /// How rating indicators look: ``RatingIndicator``.
        public var ratingIndicator: RatingIndicatorTokens
        /// How quantity steppers look: ``QuantityStepper``.
        public var quantityStepper: QuantityStepperTokens
        /// How range sliders look: ``RangeSlider``.
        public var rangeSlider: RangeSliderTokens
        /// How chip groups lay out their chips: ``ChipGroup``.
        public var chipGroup: ChipGroupTokens
        /// How filter tokens look: ``FilterToken``.
        public var filterToken: FilterTokenTokens
        /// How sort menus look: ``SortMenu``.
        public var sortMenu: SortMenuTokens
        /// How loaded images look: ``LoadedImage``.
        public var loadedImage: LoadedImageTokens
        /// How empty states look when something failed: ``EmptyState``.
        public var emptyState: EmptyStateTokens
        /// How action bars look: ``ActionBar``.
        public var actionBar: ActionBarTokens
        /// How histogram rows look: ``HistogramRow``.
        public var histogramRow: HistogramRowTokens
        /// How swipe action bars look: ``SwipeActionBar``.
        public var swipeActionBar: SwipeActionBarTokens
        /// How search fields look: ``SearchField``.
        public var searchField: SearchFieldTokens
        /// How search suggestion rows look: ``SearchSuggestionRow``.
        public var searchSuggestionRow: SearchSuggestionRowTokens
        /// How toasts look: ``Toast``.
        public var toast: ToastTokens
        /// How code fields look: ``CodeField``.
        public var codeField: CodeFieldTokens
        /// How copyable texts look: ``CopyableText``.
        public var copyableText: CopyableTextTokens
        /// How address cards look: ``AddressCard``.
        public var addressCard: AddressCardTokens
        /// How an avatar's presence dot looks: `presence(_:)` on ``Avatar``.
        public var avatarPresence: AvatarPresenceTokens
        /// How an avatar's edit button looks: `editable(action:)` on ``Avatar``.
        public var avatarEditable: AvatarEditableTokens
        /// How the ring around an avatar looks: `ring(_:)` on ``Avatar``.
        public var avatarRing: AvatarRingTokens
        /// How avatar stacks look: ``AvatarStack``.
        public var avatarStack: AvatarStackTokens
        /// How coupon fields look: ``CouponField``.
        public var couponField: CouponFieldTokens
        /// How poll option rows look: ``PollOptionRow``.
        public var pollOptionRow: PollOptionRowTokens
        /// How receipt rows look: ``ReceiptRow``.
        public var receiptRow: ReceiptRowTokens
        /// How hold-to-confirm buttons look: ``HoldToConfirmButton``.
        public var holdToConfirmButton: HoldToConfirmButtonTokens
        /// How number pads look: ``NumberPad``.
        public var numberPad: NumberPadTokens
        /// How suggestion chips look: ``SuggestionChips``.
        public var suggestionChips: SuggestionChipsTokens
        /// How quota meters look: ``QuotaMeter``.
        public var quotaMeter: QuotaMeterTokens

        /// Creates the overrides of each component; none by default, which keeps the theme's own look.
        ///
        /// - Parameters:
        ///   - chip: How chips look.
        ///   - iconButton: How icon buttons look.
        ///   - bubble: How message bubbles are shaped.
        ///   - ratingPicker: How rating pickers look.
        ///   - pageIndicator: How page indicators look.
        ///   - tagList: How tag lists mark highlighted tags.
        ///   - countdown: How countdowns look.
        ///   - stepProgress: How step bars look.
        ///   - statusTimeline: How status timelines look.
        ///   - sectionHeader: How section headers look.
        ///   - expandableText: How expandable text looks.
        ///   - factRow: How fact rows look.
        ///   - priceLabel: How price labels look.
        ///   - ratingIndicator: How rating indicators look.
        ///   - quantityStepper: How quantity steppers look.
        ///   - rangeSlider: How range sliders look.
        ///   - chipGroup: How chip groups lay out their chips.
        ///   - filterToken: How filter tokens look.
        ///   - sortMenu: How sort menus look.
        ///   - loadedImage: How loaded images look.
        ///   - emptyState: How empty states look when something failed.
        ///   - actionBar: How action bars look.
        ///   - histogramRow: How histogram rows look.
        ///   - swipeActionBar: How swipe action bars look.
        ///   - searchField: How search fields look.
        ///   - searchSuggestionRow: How search suggestion rows look.
        ///   - toast: How toasts look.
        ///   - codeField: How code fields look.
        ///   - copyableText: How copyable texts look.
        ///   - addressCard: How address cards look.
        ///   - avatarPresence: How an avatar's presence dot looks.
        ///   - avatarEditable: How an avatar's edit button looks.
        ///   - avatarRing: How the ring around an avatar looks.
        ///   - avatarStack: How avatar stacks look.
        ///   - couponField: How coupon fields look.
        ///   - pollOptionRow: How poll option rows look.
        ///   - receiptRow: How receipt rows look.
        ///   - holdToConfirmButton: How hold-to-confirm buttons look.
        ///   - numberPad: How number pads look.
        ///   - suggestionChips: How suggestion chips look.
        ///   - quotaMeter: How quota meters look.
        public init(
            chip: ChipTokens = ChipTokens(),
            iconButton: IconButtonTokens = IconButtonTokens(),
            bubble: BubbleTokens = BubbleTokens(),
            ratingPicker: RatingPickerTokens = RatingPickerTokens(),
            pageIndicator: PageIndicatorTokens = PageIndicatorTokens(),
            tagList: TagListTokens = TagListTokens(),
            countdown: CountdownTokens = CountdownTokens(),
            stepProgress: StepProgressTokens = StepProgressTokens(),
            statusTimeline: StatusTimelineTokens = StatusTimelineTokens(),
            sectionHeader: SectionHeaderTokens = SectionHeaderTokens(),
            expandableText: ExpandableTextTokens = ExpandableTextTokens(),
            factRow: FactRowTokens = FactRowTokens(),
            priceLabel: PriceLabelTokens = PriceLabelTokens(),
            ratingIndicator: RatingIndicatorTokens = RatingIndicatorTokens(),
            quantityStepper: QuantityStepperTokens = QuantityStepperTokens(),
            rangeSlider: RangeSliderTokens = RangeSliderTokens(),
            chipGroup: ChipGroupTokens = ChipGroupTokens(),
            filterToken: FilterTokenTokens = FilterTokenTokens(),
            sortMenu: SortMenuTokens = SortMenuTokens(),
            loadedImage: LoadedImageTokens = LoadedImageTokens(),
            emptyState: EmptyStateTokens = EmptyStateTokens(),
            actionBar: ActionBarTokens = ActionBarTokens(),
            histogramRow: HistogramRowTokens = HistogramRowTokens(),
            swipeActionBar: SwipeActionBarTokens = SwipeActionBarTokens(),
            searchField: SearchFieldTokens = SearchFieldTokens(),
            searchSuggestionRow: SearchSuggestionRowTokens = SearchSuggestionRowTokens(),
            toast: ToastTokens = ToastTokens(),
            codeField: CodeFieldTokens = CodeFieldTokens(),
            copyableText: CopyableTextTokens = CopyableTextTokens(),
            addressCard: AddressCardTokens = AddressCardTokens(),
            avatarPresence: AvatarPresenceTokens = AvatarPresenceTokens(),
            avatarEditable: AvatarEditableTokens = AvatarEditableTokens(),
            avatarRing: AvatarRingTokens = AvatarRingTokens(),
            avatarStack: AvatarStackTokens = AvatarStackTokens(),
            couponField: CouponFieldTokens = CouponFieldTokens(),
            pollOptionRow: PollOptionRowTokens = PollOptionRowTokens(),
            receiptRow: ReceiptRowTokens = ReceiptRowTokens(),
            holdToConfirmButton: HoldToConfirmButtonTokens = HoldToConfirmButtonTokens(),
            numberPad: NumberPadTokens = NumberPadTokens(),
            suggestionChips: SuggestionChipsTokens = SuggestionChipsTokens(),
            quotaMeter: QuotaMeterTokens = QuotaMeterTokens()
        ) {
            self.chip = chip
            self.iconButton = iconButton
            self.bubble = bubble
            self.ratingPicker = ratingPicker
            self.pageIndicator = pageIndicator
            self.tagList = tagList
            self.countdown = countdown
            self.stepProgress = stepProgress
            self.statusTimeline = statusTimeline
            self.sectionHeader = sectionHeader
            self.expandableText = expandableText
            self.factRow = factRow
            self.priceLabel = priceLabel
            self.ratingIndicator = ratingIndicator
            self.quantityStepper = quantityStepper
            self.rangeSlider = rangeSlider
            self.chipGroup = chipGroup
            self.filterToken = filterToken
            self.sortMenu = sortMenu
            self.loadedImage = loadedImage
            self.emptyState = emptyState
            self.actionBar = actionBar
            self.histogramRow = histogramRow
            self.swipeActionBar = swipeActionBar
            self.searchField = searchField
            self.searchSuggestionRow = searchSuggestionRow
            self.toast = toast
            self.codeField = codeField
            self.copyableText = copyableText
            self.addressCard = addressCard
            self.avatarPresence = avatarPresence
            self.avatarEditable = avatarEditable
            self.avatarRing = avatarRing
            self.avatarStack = avatarStack
            self.couponField = couponField
            self.pollOptionRow = pollOptionRow
            self.receiptRow = receiptRow
            self.holdToConfirmButton = holdToConfirmButton
            self.numberPad = numberPad
            self.suggestionChips = suggestionChips
            self.quotaMeter = quotaMeter
        }

        /// These components with each value `overrides` sets in place of this one: the layer drawn nearer wins.
        func overridden(by overrides: Components) -> Components {
            Components(
                chip: chip.overridden(by: overrides.chip),
                iconButton: iconButton.overridden(by: overrides.iconButton),
                bubble: bubble.overridden(by: overrides.bubble),
                ratingPicker: ratingPicker.overridden(by: overrides.ratingPicker),
                pageIndicator: pageIndicator.overridden(by: overrides.pageIndicator),
                tagList: tagList.overridden(by: overrides.tagList),
                countdown: countdown.overridden(by: overrides.countdown),
                stepProgress: stepProgress.overridden(by: overrides.stepProgress),
                statusTimeline: statusTimeline.overridden(by: overrides.statusTimeline),
                sectionHeader: sectionHeader.overridden(by: overrides.sectionHeader),
                expandableText: expandableText.overridden(by: overrides.expandableText),
                factRow: factRow.overridden(by: overrides.factRow),
                priceLabel: priceLabel.overridden(by: overrides.priceLabel),
                ratingIndicator: ratingIndicator.overridden(by: overrides.ratingIndicator),
                quantityStepper: quantityStepper.overridden(by: overrides.quantityStepper),
                rangeSlider: rangeSlider.overridden(by: overrides.rangeSlider),
                chipGroup: chipGroup.overridden(by: overrides.chipGroup),
                filterToken: filterToken.overridden(by: overrides.filterToken),
                sortMenu: sortMenu.overridden(by: overrides.sortMenu),
                loadedImage: loadedImage.overridden(by: overrides.loadedImage),
                emptyState: emptyState.overridden(by: overrides.emptyState),
                actionBar: actionBar.overridden(by: overrides.actionBar),
                histogramRow: histogramRow.overridden(by: overrides.histogramRow),
                swipeActionBar: swipeActionBar.overridden(by: overrides.swipeActionBar),
                searchField: searchField.overridden(by: overrides.searchField),
                searchSuggestionRow: searchSuggestionRow.overridden(by: overrides.searchSuggestionRow),
                toast: toast.overridden(by: overrides.toast),
                codeField: codeField.overridden(by: overrides.codeField),
                copyableText: copyableText.overridden(by: overrides.copyableText),
                addressCard: addressCard.overridden(by: overrides.addressCard),
                avatarPresence: avatarPresence.overridden(by: overrides.avatarPresence),
                avatarEditable: avatarEditable.overridden(by: overrides.avatarEditable),
                avatarRing: avatarRing.overridden(by: overrides.avatarRing),
                avatarStack: avatarStack.overridden(by: overrides.avatarStack),
                couponField: couponField.overridden(by: overrides.couponField),
                pollOptionRow: pollOptionRow.overridden(by: overrides.pollOptionRow),
                receiptRow: receiptRow.overridden(by: overrides.receiptRow),
                holdToConfirmButton: holdToConfirmButton.overridden(by: overrides.holdToConfirmButton),
                numberPad: numberPad.overridden(by: overrides.numberPad),
                suggestionChips: suggestionChips.overridden(by: overrides.suggestionChips),
                quotaMeter: quotaMeter.overridden(by: overrides.quotaMeter)
            )
        }

        /// The names of the components these overrides change, as the log writes them: "chip", "iconButton",
        /// "bubble", "priceLabel" and so on.
        var overriddenNames: [String] {
            names(differingFrom: Components())
        }

        /// The names of the components whose tokens differ between these and `other`, as the log writes them.
        func names(differingFrom other: Components) -> [String] {
            [
                ("chip", chip != other.chip),
                ("iconButton", iconButton != other.iconButton),
                ("bubble", bubble != other.bubble),
                ("ratingPicker", ratingPicker != other.ratingPicker),
                ("pageIndicator", pageIndicator != other.pageIndicator),
                ("tagList", tagList != other.tagList),
                ("countdown", countdown != other.countdown),
                ("stepProgress", stepProgress != other.stepProgress),
                ("statusTimeline", statusTimeline != other.statusTimeline),
                ("sectionHeader", sectionHeader != other.sectionHeader),
                ("expandableText", expandableText != other.expandableText),
                ("factRow", factRow != other.factRow),
                ("priceLabel", priceLabel != other.priceLabel),
                ("ratingIndicator", ratingIndicator != other.ratingIndicator),
                ("quantityStepper", quantityStepper != other.quantityStepper),
                ("rangeSlider", rangeSlider != other.rangeSlider),
                ("chipGroup", chipGroup != other.chipGroup),
                ("filterToken", filterToken != other.filterToken),
                ("sortMenu", sortMenu != other.sortMenu),
                ("loadedImage", loadedImage != other.loadedImage),
                ("emptyState", emptyState != other.emptyState),
                ("actionBar", actionBar != other.actionBar),
                ("histogramRow", histogramRow != other.histogramRow),
                ("swipeActionBar", swipeActionBar != other.swipeActionBar),
                ("searchField", searchField != other.searchField),
                ("searchSuggestionRow", searchSuggestionRow != other.searchSuggestionRow),
                ("toast", toast != other.toast),
                ("codeField", codeField != other.codeField),
                ("copyableText", copyableText != other.copyableText),
                ("addressCard", addressCard != other.addressCard),
                ("avatarPresence", avatarPresence != other.avatarPresence),
                ("avatarEditable", avatarEditable != other.avatarEditable),
                ("avatarRing", avatarRing != other.avatarRing),
                ("avatarStack", avatarStack != other.avatarStack),
                ("couponField", couponField != other.couponField),
                ("pollOptionRow", pollOptionRow != other.pollOptionRow),
                ("receiptRow", receiptRow != other.receiptRow),
                ("holdToConfirmButton", holdToConfirmButton != other.holdToConfirmButton),
                ("numberPad", numberPad != other.numberPad),
                ("suggestionChips", suggestionChips != other.suggestionChips),
                ("quotaMeter", quotaMeter != other.quotaMeter)
            ]
            .filter { $0.1 }
            .map { $0.0 }
        }
    }
}

extension EnvironmentValues {
    /// The component overrides of the part of the app a view is drawn in, nearest last; the theme's own come under
    /// them (``ResolvedTheme/components``).
    @Entry var componentOverrides = Theme.Components()
}

extension View {
    /// Changes how one kind of component looks in this view and everything below it, over the theme's own look and
    /// any overrides above.
    ///
    /// ```swift
    /// FilterBar()
    ///     .componentTokens(\.chip, ChipTokens(shape: .roundedRectangle))
    /// Toolbar()
    ///     .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40]))
    /// ```
    ///
    /// Only the values you give change; nil keeps what's under them. The kit's accessibility rules still apply
    /// afterwards, as ``Theme/Components`` says. It changes nothing VoiceOver reads. It writes to the log under
    /// "ui.theme", at notice, which component it changes where its views appear, and each component whose values
    /// change, back to none included: never the values.
    ///
    /// Don't use it for a change every screen needs: put that in the theme's ``Theme/Components``, so the whole app
    /// takes it from one place.
    ///
    /// - Made of: the environment's component overrides.
    /// - Used by: an app's screens and sections that draw a component their own way.
    ///
    /// - Parameters:
    ///   - component: The component to change, such as `\.chip`.
    ///   - tokens: Its new values.
    public func componentTokens<Tokens>(
        _ component: WritableKeyPath<Theme.Components, Tokens>,
        _ tokens: Tokens
    ) -> some View {
        var overrides = Theme.Components()
        overrides[keyPath: component] = tokens
        return modifier(ComponentTokensModifier(overrides: overrides))
    }
}

private struct ComponentTokensModifier: ViewModifier {
    let overrides: Theme.Components

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .transformEnvironment(\.componentOverrides) { [overrides] above in
                above = above.overridden(by: overrides)
            }
            .onAppear {
                ComponentTokensEvents(log: log).overridden(overrides)
            }
            .onChange(of: overrides) { previous, overrides in
                ComponentTokensEvents(log: log).changed(from: previous, to: overrides)
            }
    }
}

/// What `componentTokens(_:_:)` writes to the log, under the theme's category, "ui.theme": the components a part of
/// the app draws its own way, where its views appear and when that changes; never the values, which are the app's
/// look.
struct ComponentTokensEvents {
    private let log: Log

    /// Events written to `log`, under the theme's category.
    init(log: Log) {
        self.log = log.component(ThemeEvents.category)
    }

    /// `overrides` apply where views appeared.
    func overridden(_ overrides: Theme.Components) {
        for name in overrides.overriddenNames {
            log.notice("overridden component=\(public: name)")
        }
    }

    /// The overrides here changed from `previous` to `overrides`: each component whose tokens differ, whether it's
    /// overridden now, overridden another way, or no longer overridden.
    func changed(from previous: Theme.Components, to overrides: Theme.Components) {
        for name in overrides.names(differingFrom: previous) {
            log.notice("overrideChanged component=\(public: name)")
        }
    }
}

/// The floors the kit keeps under every component's tokens, whatever the theme and the overrides say: applied once,
/// after the last override, where each component works out its values.
///
/// Lengths never go below zero and shares stay from 0 to 1. The surface keeps the others where it draws: an edge never
/// drops below the theme's edge for things people act on (``Theme/Borders/width(for:isInteractive:resting:)``, at
/// least thin with Increase Contrast), and any material turns solid with Reduce Transparency
/// (``ResolvedTheme/material(for:)``). A control's label always takes taps over at least ``HitArea/minimumSize``
/// (``ButtonChromeLook/labelAccessibility``), and motion goes through the theme's resolved ``Theme/MotionStyle``.
enum TokenSafety {
    /// `length`, never below zero; zero when it isn't a number.
    static func length(_ length: CGFloat) -> CGFloat {
        length.isNaN ? 0 : max(length, 0)
    }

    /// `padding` with no side below zero.
    static func padding(_ padding: Theme.ControlPadding) -> Theme.ControlPadding {
        Theme.ControlPadding(vertical: length(padding.vertical), horizontal: length(padding.horizontal))
    }

    /// `share` kept from 0 to 1; 1 when it isn't a number.
    static func share(_ share: CGFloat) -> CGFloat {
        share.isNaN ? 1 : min(max(share, 0), 1)
    }
}
