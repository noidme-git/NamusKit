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
    /// The tokens of more components follow the same pattern as they're added.
    public struct Components: Sendable, Hashable {
        /// How chips look: ``Chip`` and ``ChipToggleStyle``.
        public var chip: ChipTokens
        /// How icon buttons look: ``IconButton``.
        public var iconButton: IconButtonTokens
        /// How message bubbles are shaped: ``BubbleShape``.
        public var bubble: BubbleTokens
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

        /// Creates the overrides of each component; none by default, which keeps the theme's own look.
        ///
        /// - Parameters:
        ///   - chip: How chips look.
        ///   - iconButton: How icon buttons look.
        ///   - bubble: How message bubbles are shaped.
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
        public init(
            chip: ChipTokens = ChipTokens(),
            iconButton: IconButtonTokens = IconButtonTokens(),
            bubble: BubbleTokens = BubbleTokens(),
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
            avatarRing: AvatarRingTokens = AvatarRingTokens()
        ) {
            self.chip = chip
            self.iconButton = iconButton
            self.bubble = bubble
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
        }

        /// These components with each value `overrides` sets in place of this one: the layer drawn nearer wins.
        func overridden(by overrides: Components) -> Components {
            Components(
                chip: chip.overridden(by: overrides.chip),
                iconButton: iconButton.overridden(by: overrides.iconButton),
                bubble: bubble.overridden(by: overrides.bubble),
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
                avatarRing: avatarRing.overridden(by: overrides.avatarRing)
            )
        }

        /// The names of the components these overrides change, as the log writes them: "chip", "iconButton",
        /// "bubble".
        var overriddenNames: [String] {
            names(differingFrom: Components())
        }

        /// The names of the components whose tokens differ between these and `other`, as the log writes them.
        func names(differingFrom other: Components) -> [String] {
            [
                ("chip", chip != other.chip),
                ("iconButton", iconButton != other.iconButton),
                ("bubble", bubble != other.bubble),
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
                ("avatarRing", avatarRing != other.avatarRing)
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
