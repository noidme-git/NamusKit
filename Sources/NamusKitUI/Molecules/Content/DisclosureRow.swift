import NamusKitCore
import SwiftUI

/// A row that opens to show its content and closes to hide it again, such as a common question over its reply, or a
/// group of choices kept under one heading.
///
/// ```swift
/// DisclosureRow("Can I cancel after paying?") {
///     Text("Yes, until it ships: open the order and choose Cancel.")
/// }
/// DisclosureRow(Text(section.title), isExpanded: $showsSection) { SectionItems(section) }
/// ```
///
/// It's the system's `DisclosureGroup` drawn in ``DisclosureRowStyle``, which an app can give its own groups so they
/// look the same: the title in the headline role, a chevron after it, the content under it while it's open, and a
/// separator under the row. Whether it's open can be the app's, through `isExpanded`; otherwise the row keeps it, and
/// starts closed.
///
/// VoiceOver reads the title as a button, then "Expanded" or "Collapsed", and opening it moves VoiceOver into the
/// content. It writes to the log under "ui.disclosure-row", at info, each time a person opens or closes it; never the
/// title or the content.
///
/// Don't use it to cut long words to a few lines: that's ``ExpandableText``.
///
/// - Made of: a `DisclosureGroup` in ``DisclosureRowStyle``.
/// - Used by: ``PromotionList``'s offers that ended, and an app's questions and answers, and its menus' sections.
public struct DisclosureRow<Content: View>: View {
    private let title: Text
    private let isExpanded: Binding<Bool>?
    private let content: Content

    /// Creates a disclosure row from a localized string in the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        isExpanded: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(Text(titleKey), isExpanded: isExpanded, content: content)
    }

    /// Creates a disclosure row from a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        isExpanded: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(Text(titleResource), isExpanded: isExpanded, content: content)
    }

    /// Creates a disclosure row from a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        isExpanded: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(Text(title), isExpanded: isExpanded, content: content)
    }

    /// Creates a disclosure row from a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: The words the row is named by, such as a question.
    ///   - isExpanded: Whether the content shows; nil, the default, for the row to keep it.
    ///   - content: What the row shows while it's open, such as an answer.
    public init(_ title: Text, isExpanded: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isExpanded = isExpanded
        self.content = content()
    }

    @State private var ownIsExpanded = false

    /// The row.
    public var body: some View {
        DisclosureGroup(isExpanded: isExpanded ?? $ownIsExpanded) {
            content
        } label: {
            title
        }
        .disclosureGroupStyle(DisclosureRowStyle())
    }
}

/// Draws the system's `DisclosureGroup` as a row: its label in the headline role with a chevron after it, as one
/// button that opens and closes it, its content under it while it's open, and a separator under the row.
///
/// ```swift
/// DisclosureGroup("Delivery", isExpanded: $showsDelivery) { DeliveryDetails() }
///     .disclosureGroupStyle(DisclosureRowStyle())
/// ```
///
/// The chevron points along the line, toward the trailing side, while the group is closed, and down while it's open;
/// it swaps as the theme moves symbols, and the content fades in and out with the theme's standard motion, so neither
/// slides for people who turned motion down. The label wraps to as many lines as it needs, and the row is never
/// shorter than the theme's minimum row height. The content's views stack one under another with no space between
/// them, so they read as one block; for space between them, give the group one stack of your own with the spacing you
/// want. Disabled, the row dims to the theme's disabled opacity and doesn't open or close. Right to left, the chevron
/// points the other way.
///
/// VoiceOver reads the label as a button, then "Expanded" or "Collapsed"; when a person opens it, VoiceOver moves into
/// the content, a group read in its own order. Voice Control answers to the label. Hardware keyboards and Full
/// Keyboard Access reach the button, which shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.disclosure-row", at info, each time a person opens or closes it; never the label or
/// the content.
///
/// - Made of: the label in the headline role and an ``Icon`` chevron, in a button with no chrome of its own, inside
///   room for script marks; the content; and a ``Separator``.
/// - Used by: ``DisclosureRow``; the collapsible sections of ``DetailTemplate``, ``FormTemplate``, ``InfoTemplate``,
///   ``SearchTemplate`` and ``SettingsTemplate``; and an app's disclosure groups.
public struct DisclosureRowStyle: DisclosureGroupStyle {
    /// The room at each side of the label and the chevron, in points.
    private let labelInset: CGFloat
    /// Whether a separator runs under the row.
    private let showsSeparator: Bool

    /// Creates the style.
    public init() {
        self.init(labelInset: 0, showsSeparator: true)
    }

    /// The style as a template's collapsible section header takes it: the label and the chevron `labelInset` points
    /// in from each side, at the inner margin of the card the section's rows sit on, and a separator under the row
    /// only where `showsSeparator`, since the template's other sections have none.
    init(labelInset: CGFloat, showsSeparator: Bool) {
        self.labelInset = labelInset
        self.showsSeparator = showsSeparator
    }

    /// The group, drawn as a row.
    public func makeBody(configuration: Configuration) -> some View {
        DisclosureRowChrome(configuration: configuration, labelInset: labelInset, showsSeparator: showsSeparator)
    }
}

/// A disclosure group as a row: the button that opens and closes it, its content while it's open, and the separator
/// where it has one.
private struct DisclosureRowChrome: View {
    typealias RowAction = DisclosureRowLook.RowAction

    let configuration: DisclosureGroupStyleConfiguration
    let labelInset: CGFloat
    let showsSeparator: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @AccessibilityFocusState private var isReadingContent: Bool
    @State private var movesReadingToContent = false

    var body: some View {
        let isExpanded = configuration.isExpanded
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: theme.spacing.xSmall) {
                    configuration.label
                        .textLook(DisclosureRowLook.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .textMarkRoom(.vertical)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Icon(
                        systemImage: DisclosureRowLook.chevron(isExpanded: isExpanded),
                        textStyle: DisclosureRowLook.title.textStyle
                    )
                    .motionSymbolSwap()
                }
                .padding(.horizontal, labelInset)
                .frame(minHeight: theme.density.minimumRowHeight)
                .opacity(isEnabled ? 1 : theme.opacities.disabled)
                .contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
            .viewAccessibility(DisclosureRowLook.accessibility(isExpanded: isExpanded)) { (_: RowAction) in
                toggle()
            }
            if isExpanded {
                // One stack around the content, as the content is one view for each view the app gave: the space
                // under it, its group, VoiceOver's focus and its fade apply to the whole of it, once.
                VStack(alignment: .leading, spacing: 0) {
                    configuration.content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, theme.spacing.small)
                .viewAccessibility(DisclosureRowLook.contentAccessibility)
                .accessibilityFocused($isReadingContent)
                .onAppear {
                    // The person opened it: VoiceOver follows them into what it shows.
                    if movesReadingToContent {
                        movesReadingToContent = false
                        isReadingContent = true
                    }
                }
                .motionTransition(.opacity)
            }
            if showsSeparator {
                Separator()
            }
        }
    }

    /// A tap, or activating the row as VoiceOver does: opens or closes it, and writes which.
    private func toggle() {
        movesReadingToContent = DisclosureRowLook.toggle(
            configuration.$isExpanded,
            motion: theme.motion,
            events: DisclosureRowEvents(log: log)
        )
    }
}

/// How a disclosure row looks, reads and opens: pure value code, but for ``toggle(_:motion:events:)``, which writes
/// what a person did.
enum DisclosureRowLook {
    /// The title's look: the headline role.
    static let title = TextLook(.headline)

    /// The chevron: along the line toward the trailing side while closed, which turns right to left, and down while
    /// open.
    static func chevron(isExpanded: Bool) -> String {
        isExpanded ? "chevron.down" : "chevron.forward"
    }

    /// "Expanded": VoiceOver's value for a row whose content shows.
    static var expandedWords: LocalizedStringResource {
        LocalizedStringResource(
            "disclosure-row.expanded",
            defaultValue: "Expanded",
            bundle: #bundle,
            comment: "VoiceOver's value for a row that opens, such as a question, while what it holds shows."
        )
    }

    /// "Collapsed": VoiceOver's value for a row whose content is hidden.
    static var collapsedWords: LocalizedStringResource {
        LocalizedStringResource(
            "disclosure-row.collapsed",
            defaultValue: "Collapsed",
            bundle: #bundle,
            comment: "VoiceOver's value for a row that opens, such as a question, while what it holds is hidden."
        )
    }

    /// What VoiceOver hears of the row's button: its title, as drawn, then whether it's open; and taps over the
    /// minimum area. Activating it, as VoiceOver, Voice Control and Full Keyboard Access do, runs the row's own tap,
    /// ``RowAction/toggle``, so it's written alike.
    static func accessibility(isExpanded: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: .kit(isExpanded ? expandedWords : collapsedWords),
            activation: ViewAccessibility.ActionValue(RowAction.toggle),
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What activating the row asks for.
    enum RowAction: Hashable, Sendable {
        /// Open it where it's closed and close it where it's open, as a tap does.
        case toggle
    }

    /// The content while it shows: one group, which VoiceOver moves into when a person opens the row, its parts read
    /// in their own order.
    static let contentAccessibility = ViewAccessibility(element: .container)

    /// What a tap does: writes whether the row opens or closes, then turns `isExpanded` over in the standard motion of
    /// `motion`. True where it opened, so VoiceOver moves into the content.
    static func toggle(_ isExpanded: Binding<Bool>, motion: Theme.MotionStyle, events: DisclosureRowEvents) -> Bool {
        let opens = !isExpanded.wrappedValue
        if opens {
            events.expanded()
        } else {
            events.collapsed()
        }
        withAnimation(motion.animation(.standard)) {
            isExpanded.wrappedValue = opens
        }
        return opens
    }
}

/// What a disclosure row writes to the log, under "ui.disclosure-row": each time a person opens or closes it. Never its
/// title or content.
struct DisclosureRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.disclosure-row"

    /// Events written to `log`, under the disclosure row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the row, so its content shows.
    func expanded() {
        log.info("expanded")
    }

    /// A person closed the row, so its content is hidden again.
    func collapsed() {
        log.info("collapsed")
    }
}

#Preview("Disclosure row") {
    ThemesPreview {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureRow(String("Can I cancel after paying?"), isExpanded: .constant(true)) {
                Text(verbatim: "Yes, until it ships: open the order and choose Cancel.")
            }
            DisclosureRow(String("When will my refund arrive?")) {
                Text(verbatim: "Within 5 working days of the item reaching us.")
            }
            DisclosureGroup(String("Delivery")) {
                Text(verbatim: "Free over ₹499.")
            }
            .disclosureGroupStyle(DisclosureRowStyle())
            DisclosureRow(String("Exchanges")) {
                EmptyView()
            }
            .disabled(true)
        }
        .frame(width: 320)
    }
}
