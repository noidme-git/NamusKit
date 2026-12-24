import NamusKitCore
import SwiftUI

/// The title of a section of a screen, with how many things it holds and an action for all of them, such as "Similar
/// items 24 · See All".
///
/// ```swift
/// SectionHeader("Similar items", count: similar.count, actionTitle: "See All") { showAll() }
/// SectionHeader("Recent")
/// ```
///
/// The title is in the headline role unless its ``SectionHeaderTokens`` say otherwise, the count after it in the
/// secondary role, in the person's digits, and the action at the trailing edge, a ``TextButtonStyle`` button in the
/// tokens' tone. At accessibility text sizes the action goes under the title, so neither is squeezed; the title wraps
/// rather than being cut short. It keeps the theme's smallest spacing, grown with the text, around its edges, so the
/// marks Devanagari, Tamil and Telugu draw above and below the line, and a heavy title's side bearings, stay inside
/// it. So its title starts that far in from its frame, ``Spacing/xxSmall`` (2 points at the regular density and text
/// size, more at larger sizes): to line it up with a list or grid below it, give the header that much less inset. The
/// title and the action's words are the same kind: both localized keys, both resources, both strings shown as they
/// are, or both `Text`.
///
/// VoiceOver reads the title and count as one heading, "Similar items, 24", then the action as a button named by its
/// words, which Voice Control answers to; a template that reads its sections' headers as headings leaves this one as
/// it is, so the action isn't read as one. Hardware keyboards and Full Keyboard Access reach the action, which shows
/// the theme's focus ring and takes taps over at least ``HitArea/minimumSize``. Disabled, the action's words turn to
/// the secondary text colour, and it doesn't run, however it's asked.
///
/// It writes to the log under "ui.section-header", at info, each tap on its action, and each activation of it by
/// VoiceOver, Voice Control or Full Keyboard Access, which runs as a tap does; never its title or the action's words.
///
/// Don't use it inside a `List` section: give the section a header there, which the system styles. Don't make the title
/// a button: put what it opens in the action.
///
/// - Made of: the title in a text role, a ``CountText``, a button in ``TextButtonStyle``, and room for script marks.
/// - Used by: ``FacetSection``, ``FactList``, ``OptionSearchList`` and ``PeoplePicker`` over a group of options,
///   ``BundlePicker`` over its items,
///   ``MediaGrid`` over each section of its items, ``PromotionList`` over its offers,
///   ``Shelf`` over its cards,
///   ``LocationPicker`` over each of its ways to choose,
///   ``ThumbnailStrip`` over its pictures, and an app's storefront rails,
///   search results and profile sections.
public struct SectionHeader: View {
    private let title: Text
    private let count: Int?
    private let actionTitle: Text?
    private let action: (() -> Void)?
    /// VoiceOver's name for the action where its words alone don't say what it acts on; nil to read its words.
    private let actionName: Text?
    /// Whether the action goes once it has run, so VoiceOver's focus moves to the heading rather than being lost.
    private let focusesHeadingAfterAction: Bool
    /// VoiceOver's focus on the heading, where the view around the header moves it; nil for the header's own.
    private let headingFocus: AccessibilityFocusState<Bool>.Binding?

    /// Creates a section header titled by a localized string from the app's main bundle, its action named by another.
    ///
    /// - Parameters:
    ///   - titleKey: The section's title.
    ///   - count: How many things the section holds, shown after the title; none by default.
    ///   - actionTitle: The words of the action, such as "See All"; with `action`, the header has a button.
    ///   - action: What the button does.
    public init(
        _ titleKey: LocalizedStringKey,
        count: Int? = nil,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(Text(titleKey), count: count, actionTitle: actionTitle.map { Text($0) }, action: action)
    }

    /// Creates a section header titled by a localized string resource, such as one from a package's own bundle, its
    /// action named by another.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        count: Int? = nil,
        actionTitle: LocalizedStringResource? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(Text(titleResource), count: count, actionTitle: actionTitle.map { Text($0) }, action: action)
    }

    /// Creates a section header titled by a string shown as it is, its action named by another.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        count: Int? = nil,
        actionTitle: Title? = nil,
        action: (() -> Void)? = nil
    ) {
        self.init(Text(title), count: count, actionTitle: actionTitle.map { Text($0) }, action: action)
    }

    /// Creates a section header titled by a `Text` you have formatted, its action named by another.
    ///
    /// - Parameters:
    ///   - title: The section's title.
    ///   - count: How many things the section holds, shown after the title; none by default.
    ///   - actionTitle: The words of the action, such as "See All"; with `action`, the header has a button.
    ///   - action: What the button does.
    public init(_ title: Text, count: Int? = nil, actionTitle: Text? = nil, action: (() -> Void)? = nil) {
        self.init(
            title,
            count: count,
            actionTitle: actionTitle,
            actionName: nil,
            focusesHeadingAfterAction: false,
            action: action
        )
    }

    /// Creates a header as the public initializers do, whose action VoiceOver reads by `actionName` where its words
    /// alone don't say what it acts on, as each facet's Clear in a sheet of filters, "Clear Colour"; Voice Control
    /// answers to its words and to `actionName`. Where `focusesHeadingAfterAction`, the action goes once it has run,
    /// as Clear does once nothing is left to clear, so VoiceOver's focus moves to the heading rather than being lost
    /// with the button. Given `headingFocus`, VoiceOver's focus on the heading is the view around the header's, which
    /// moves it there when something of its own goes, as a shelf's Try Again does.
    init(
        _ title: Text,
        count: Int? = nil,
        actionTitle: Text?,
        actionName: Text?,
        focusesHeadingAfterAction: Bool,
        headingFocus: AccessibilityFocusState<Bool>.Binding? = nil,
        action: (() -> Void)?
    ) {
        self.title = title
        self.count = count
        self.actionTitle = actionTitle
        self.action = action
        self.actionName = actionName
        self.focusesHeadingAfterAction = focusesHeadingAfterAction
        self.headingFocus = headingFocus
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @AccessibilityFocusState private var isHeadingFocused: Bool

    /// The header.
    public var body: some View {
        let tokens = theme.components.sectionHeader
        let focus = headingFocus ?? $isHeadingFocused
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: tokens.spacing(in: theme),
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                title
                    .textRole(tokens.resolvedTitleTextRole)
                    .fixedSize(horizontal: false, vertical: true)
                if let count {
                    CountText(count)
                        .textRole(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(SectionHeaderLook.titleAccessibility)
            .accessibilityFocused(focus)
            if let actionTitle, let action {
                let isEnabled = isEnabled
                let accessibility = SectionHeaderLook.actionAccessibility(title: actionTitle, name: actionName)
                let run = {
                    Self.perform(action, events: SectionHeaderEvents(log: log))
                    if focusesHeadingAfterAction {
                        focus.wrappedValue = true
                    }
                }
                Button(action: run) {
                    actionTitle
                }
                .buttonStyle(TextButtonStyle(tone: tokens.resolvedActionTone))
                .viewAccessibility(accessibility) { (_: SectionHeaderLook.Action) in
                    // A disabled action never runs, however it's asked.
                    if isEnabled {
                        run()
                    }
                }
            }
        }
        .textMarkRoom()
        .containerValue(\.carriesHeading, true)
    }

    /// What a tap on the action does: writes it to `events`, then runs `action`.
    static func perform(_ action: () -> Void, events: SectionHeaderEvents) {
        events.actionTapped()
        action()
    }
}

/// What VoiceOver hears of a section header: pure value code, which writes nothing to the log.
enum SectionHeaderLook {
    /// The title and count: one element, read as a heading.
    static let titleAccessibility = ViewAccessibility(element: .combined, traits: .isHeader)

    /// What VoiceOver and Voice Control know the action by besides its words, `title`: nothing more where it has no
    /// `name`; else VoiceOver reads `name` in their place, saying what the action acts on, "Clear Colour", and Voice
    /// Control answers to the words it shows first, then to `name`. Activating it, as VoiceOver's double tap, Voice
    /// Control's "Tap" and Full Keyboard Access do, runs ``Action/run``: the header's own tap, so it's written alike.
    /// One value either way, so the button keeps its identity.
    static func actionAccessibility(title: Text, name: Text?) -> ViewAccessibility {
        let activation = ViewAccessibility.ActionValue(Action.run)
        guard let name else { return ViewAccessibility(activation: activation) }
        return ViewAccessibility(
            label: .words(.given(name)),
            activation: activation,
            inputLabels: [.given(title), .given(name)]
        )
    }

    /// What activating a section header's action asks for, through VoiceOver, Voice Control or Full Keyboard Access.
    enum Action: Hashable, Sendable {
        /// Run the action as a tap does: written, then the app's action.
        case run
    }
}

/// What a section header writes to the log, under "ui.section-header": each tap on its action. Never its words.
struct SectionHeaderEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.section-header"

    /// Events written to `log`, under the section header's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People tapped the header's action.
    func actionTapped() {
        log.info("actionTapped")
    }
}

#Preview("Section header") {
    ThemesPreview {
        SectionHeader(String("Similar items"), count: 24, actionTitle: String("See All")) {}
            .frame(width: 300)
        SectionHeader(String("Recent"))
            .frame(width: 300)
        SectionHeader(String("Reviews"), actionTitle: String("Write one")) {}
            .componentTokens(\.sectionHeader, SectionHeaderTokens(titleTextRole: .title, actionTone: .success))
            .frame(width: 300)
    }
}
