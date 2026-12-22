import NamusKitCore
import SwiftUI

/// A compact label on the theme's chip surface, such as a tag or a filter, optionally with a symbol before its title
/// and an accessory after it.
///
/// A selected chip is drawn in the accent's colours and leads with a checkmark, in place of its own symbol, so
/// selection never shows by colour alone; VoiceOver reports it as selected. A chip given a tone, such as a tag two
/// people share or the reaction a person gave, is drawn in that tone's quiet colours without being selected: no
/// checkmark, and no selected trait. Selection wins over a tone. The accessory sits after the title, on the same
/// surface, for what a component adds to a chip: a remove button, a count, a "+".
///
/// ```swift
/// Chip("Design", systemImage: "paintbrush")
/// Chip("Hiking", systemImage: "person.2", tone: .accent)
/// Chip(reaction.emoji, tone: reaction.includesYou ? .accent : nil) {
///     CountText(reaction.count)
/// }
/// Chip(Text(filter.name)) {
///     IconButton("Remove", systemImage: "xmark", style: .borderless) { remove(filter) }
/// }
/// ```
///
/// For a chip people turn on and off, use a `Toggle` with ``ChipToggleStyle``:
///
/// ```swift
/// Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)
/// ```
///
/// Its shape, edge, padding and type come from the theme, and an app changes them for every chip, or for the chips of
/// one part of it, with ``ChipTokens``. Its title stays on one line, and wraps at the accessibility text
/// sizes rather than being cut short. VoiceOver reads the symbol and title as one element, selected or not, and the
/// accessory as its own elements, so a remove button keeps its name; a component that wants one element for all of it,
/// such as a reaction's "Thumbs up, 3, including you", combines them and gives the label. A tone is colour alone, so
/// say what it means another way too: a symbol, or the words VoiceOver reads. With Differentiate Without Color on, a
/// chip in a tone is outlined in it as well. The chip only draws, and writes
/// nothing to the log; the toggle style and the accessory's own controls write what people do.
///
/// Don't make a chip a button by tapping it: use ``ChipToggleStyle`` for a choice, and a button for an action.
///
/// - Made of: the theme's chip surface and an ``Icon`` before the title; the accessory is the caller's.
/// - Used by: ``CartRow``'s options, ``ChipToggleStyle``, ``FilterToken``, ``ReactionStrip``, ``SuggestionChips``,
///   ``SwatchPicker``, ``TabStrip``,
///   ``TagList``, ``VoiceClipPlayer``,
///   ``VoiceSearchOverlay``'s language,
///   and an app's tags, filters and reactions.
public struct Chip<Accessory: View>: View {
    private let title: Text
    private let systemImage: String?
    private let isSelected: Bool
    private let tone: Tone?
    private let accessory: Accessory
    /// What VoiceOver hears of the symbol and title in place of the title's own words, for a component whose title
    /// doesn't say all of it, as a filter's token titled by a range reads its facet first; nil, the default, reads the
    /// title.
    var titleReading: ViewAccessibility.Words?

    /// Creates a chip titled by a localized string from the app's main bundle, with an accessory after its title.
    ///
    /// - Parameters:
    ///   - titleKey: The chip's title.
    ///   - systemImage: An SF Symbol before the title; none by default.
    ///   - isSelected: Whether the chip is selected: the accent's colours and a checkmark.
    ///   - tone: A tone to draw the chip in without selecting it, for a state such as a reaction a person gave; none
    ///     by default.
    ///   - accessory: What follows the title, such as a remove button or a count.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleKey),
            systemImage: systemImage,
            isSelected: isSelected,
            tone: tone,
            accessory: accessory()
        )
    }

    /// Creates a chip titled by a localized string resource, such as one from a package's own bundle, with an
    /// accessory after its title.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(titleResource),
            systemImage: systemImage,
            isSelected: isSelected,
            tone: tone,
            accessory: accessory()
        )
    }

    /// Creates a chip titled by a string shown as it is, with an accessory after its title.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: Text(title),
            systemImage: systemImage,
            isSelected: isSelected,
            tone: tone,
            accessory: accessory()
        )
    }

    /// Creates a chip titled by a `Text` you have formatted or styled, with an accessory after its title.
    public init(
        _ title: Text,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            isSelected: isSelected,
            tone: tone,
            accessory: accessory()
        )
    }

    private init(title: Text, systemImage: String?, isSelected: Bool, tone: Tone?, accessory: Accessory) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.tone = tone
        self.accessory = accessory
    }

    /// The chip.
    public var body: some View {
        ChipChrome(
            isSelected: isSelected,
            tone: tone,
            isInteractive: false,
            systemImage: systemImage,
            titleReading: titleReading
        ) {
            title
        } accessory: {
            accessory
        }
    }
}

extension Chip where Accessory == EmptyView {
    /// Creates a chip titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The chip's title.
    ///   - systemImage: An SF Symbol before the title; none by default.
    ///   - isSelected: Whether the chip is selected: the accent's colours and a checkmark.
    ///   - tone: A tone to draw the chip in without selecting it, for a state such as a reaction a person gave; none
    ///     by default.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil
    ) {
        self.init(titleKey, systemImage: systemImage, isSelected: isSelected, tone: tone) { EmptyView() }
    }

    /// Creates a chip titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil
    ) {
        self.init(titleResource, systemImage: systemImage, isSelected: isSelected, tone: tone) {
            EmptyView()
        }
    }

    /// Creates a chip titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String? = nil,
        isSelected: Bool = false,
        tone: Tone? = nil
    ) {
        self.init(title, systemImage: systemImage, isSelected: isSelected, tone: tone) { EmptyView() }
    }

    /// Creates a chip titled by a `Text` you have formatted or styled.
    public init(_ title: Text, systemImage: String? = nil, isSelected: Bool = false, tone: Tone? = nil) {
        self.init(title, systemImage: systemImage, isSelected: isSelected, tone: tone) { EmptyView() }
    }
}

/// A chip drawn as the label of a button that acts, such as a suggestion people tap to send or a cart line's options
/// people tap to change, or that chooses, such as a tab or one of a rail split's choices at accessibility sizes,
/// selected while it's chosen: the chip's chrome, as something people act on, so it takes the theme's edge for controls
/// where the theme draws one, and the selected look, with its checkmark, for the one chosen. The button around it reads
/// it, writes its taps and draws the focus ring; the chip only draws. Internal: a component that offers actions, tabs
/// or choices as chips draws them with it, and an app uses a button or ``ChipToggleStyle``.
struct ChipButtonLabel<Title: View>: View {
    /// The chip's words, and what follows them, such as a tab's count; or the app's label for a choice.
    let title: Title
    /// An SF Symbol before the words; none for most.
    var systemImage: String?
    /// An SF Symbol after the words, in their colour and size, such as a chevron saying the chip opens a choice;
    /// decoration VoiceOver skips, since the button says what it does. None for most.
    var trailingSystemImage: String?
    /// Whether the chip is the one chosen, such as a chosen tab or choice: the accent's colours and a checkmark; the
    /// button around it gives VoiceOver the selected trait. False for most.
    var isSelected = false

    var body: some View {
        ChipChrome(isSelected: isSelected, tone: nil, isInteractive: true, systemImage: systemImage) {
            title
        } accessory: {
            if let trailingSystemImage {
                Icon(systemImage: trailingSystemImage, coloring: .inherited)
            }
        }
    }
}

/// A toggle drawn as a chip: selected, with a checkmark, while it's on. VoiceOver reports it as a toggle, and as
/// selected while on. Each tap, or VoiceOver's activation, plays the theme's selection haptic; a change the app makes,
/// such as a saved filter it turns on, plays none. A ``ChipGroup`` draws an option the app marked in the mark's tone
/// while it's off, as a ``Chip`` draws its tone; selection wins over it.
///
/// It writes to the log under "ui.chip": each tap at info, and each change of its value, by a person or by the app,
/// at debug. Never its label.
///
/// ```swift
/// Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)
/// ```
///
/// Don't use it for an action that isn't a choice, such as "Add": that's a button.
///
/// - Made of: a ``Chip``'s chrome around the toggle's label.
/// - Used by: ``ChipGroup``, ``QuestionAnswerRow``'s and ``ReviewRow``'s Helpful, and an app's filters and choices.
public struct ChipToggleStyle: ToggleStyle {
    /// The tone the chip is drawn in while it's off, such as a marked option's in a chip group; none for most.
    private let tone: Tone?

    /// Creates the style.
    public init() {
        tone = nil
    }

    /// Creates the style for a chip drawn in `tone` while it's off, as a chip group draws an option the app marked.
    init(tone: Tone?) {
        self.tone = tone
    }

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        ChipToggle(configuration: configuration, tone: tone)
    }
}

/// A toggle's chip, its haptic, and what it writes to the log.
struct ChipToggle: View {
    let configuration: ToggleStyleConfiguration
    /// The tone the chip is drawn in while it's off; none for most.
    let tone: Tone?

    /// The category its entries carry; a constant, read from anywhere.
    nonisolated static let category = "ui.chip"

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// How many times a person turned it, which plays the haptic: a change the app makes plays none.
    @State private var turns = 0

    /// The shape the toggle's focus ring follows: the chip's own, from its tokens in `theme`.
    static func focusShape(in theme: ResolvedTheme) -> SurfaceShape {
        ChipMetrics(theme.components.chip, in: theme).shape
    }

    var body: some View {
        Button {
            turns += 1
            ToggleEvents(log: log, category: Self.category).toggle(configuration.$isOn)
        } label: {
            ChipChrome(isSelected: configuration.isOn, tone: tone, isInteractive: true, systemImage: nil) {
                configuration.label
            } accessory: {
                EmptyView()
            }
        }
        .buttonStyle(MarkButtonStyle(focusShape: Self.focusShape(in: theme)))
        .viewAccessibility(Self.accessibility(isOn: configuration.isOn))
        .haptic(.selection, trigger: turns)
        .onChange(of: configuration.isOn) { _, isOn in
            ToggleEvents(log: log, category: Self.category).changed(isOn: isOn)
        }
    }

    /// What VoiceOver hears of a chip toggle: its label, as a toggle, selected while it's on. Its chip takes taps as
    /// a kit button's label does, ``ButtonChromeLook/labelAccessibility``.
    nonisolated static func accessibility(isOn: Bool) -> ViewAccessibility {
        .toggle(isOn: isOn)
    }
}

extension ToggleStyle where Self == ChipToggleStyle {
    /// A toggle drawn as a chip, such as a filter.
    public static var chip: ChipToggleStyle {
        ChipToggleStyle()
    }
}

/// A chip's surface, type, padding and leading symbol, around any title, with the accessory after it, in the chip
/// tokens where it's drawn.
private struct ChipChrome<Title: View, Accessory: View>: View {
    let isSelected: Bool
    let tone: Tone?
    let isInteractive: Bool
    let systemImage: String?
    let titleReading: ViewAccessibility.Words?
    let title: Title
    let accessory: Accessory

    init(
        isSelected: Bool,
        tone: Tone?,
        isInteractive: Bool,
        systemImage: String?,
        titleReading: ViewAccessibility.Words? = nil,
        @ViewBuilder title: () -> Title,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.isSelected = isSelected
        self.tone = tone
        self.isInteractive = isInteractive
        self.systemImage = systemImage
        self.titleReading = titleReading
        self.title = title()
        self.accessory = accessory()
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.chip
        let metrics = ChipMetrics(tokens, in: theme)
        let look = ChipLook(isSelected: isSelected, tone: tone, isInteractive: isInteractive, tokens: tokens)
        HStack(spacing: metrics.spacing) {
            HStack(spacing: metrics.spacing) {
                if let symbol = look.symbol(systemImage) {
                    Icon(systemImage: symbol, coloring: .inherited)
                }
                title
            }
            .viewAccessibility(look.titleAccessibility(reading: titleReading))
            accessory
        }
        .textLook(metrics.text)
        .lineLimit(theme.labelLineLimit)
        .padding(.horizontal, metrics.padding.horizontal)
        .padding(.vertical, metrics.padding.vertical)
        .surface(look.request, in: metrics.shape)
    }
}

#Preview("Chip") {
    ThemesPreview {
        Chip(String("Design"), systemImage: "paintbrush")
        Chip(String("Design"), systemImage: "paintbrush", isSelected: true)
        Chip(String("Hiking"), tone: .accent)
        Chip(String("Hiking"), tone: .success)
            .forcingAccessibility(.differentiatesWithoutColor)
        Chip(String("👍"), tone: .accent) {
            CountText(12)
        }
        Toggle(isOn: .constant(true)) { Text(verbatim: "Unread") }
            .toggleStyle(.chip)
        Toggle(isOn: .constant(false)) { Text(verbatim: "Unread") }
            .toggleStyle(.chip)
    }
}

#Preview("Chip with tokens") {
    ThemesPreview {
        Chip(String("Design"), systemImage: "paintbrush")
        Chip(String("Design"), isSelected: true)
            .componentTokens(\.chip, ChipTokens(shape: .roundedRectangle, selectedTone: .success))
        Chip(String("Design"))
            .componentTokens(\.chip, ChipTokens(padding: Theme.ControlPadding(vertical: 2, horizontal: 8)))
    }
}
