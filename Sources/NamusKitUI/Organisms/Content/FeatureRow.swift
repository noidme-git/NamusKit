import SwiftUI

/// A benefit or a reason, with an icon: what onboarding, "What's new", a permission's explanation or a plan's list of
/// what it includes shows, a row at a time.
///
/// ```swift
/// FeatureRow(
///     "Private by design",
///     detail: Text("Messages are sealed on your phone before they leave it."),
///     systemImage: "lock.fill"
/// )
/// FeatureRow("Works offline", systemImage: "antenna.radiowaves.left.and.right.slash", tone: .success)
/// ```
///
/// The icon is filled in the tone, a rounded square unless the ``FeatureRowTokens`` say otherwise, and sized by a text
/// style, so it grows with the text; the title is in the headline role and the detail under it in the secondary role.
/// At accessibility text sizes the icon goes above the words, so the words keep the row's width, and they wrap rather
/// than being cut short. It keeps room at its edges for the marks Devanagari, Tamil and Telugu draw above and below
/// the line.
///
/// VoiceOver reads the row as one element, the title then the detail, and skips the icon, which the words explain.
///
/// It only draws, and writes nothing to the log: the screen it's on writes that it appeared.
///
/// Don't make it a button: a row people act on is a ``ListRow``. Don't use it for a plan's price or terms: Apple's
/// StoreKit views show those, with this row beside them for what the plan includes.
///
/// - Made of: an ``IconTile`` in the tone, the title and detail in text roles, in the theme's side-by-side layout
///   inside room for script marks.
/// - Used by: an app's onboarding, "What's new", permission and plan screens.
public struct FeatureRow: View {
    private let title: Text
    private let detail: Text?
    private let systemImage: String
    private let tone: Tone

    /// Creates a feature row titled by a localized string from the app's main bundle.
    public init(_ titleKey: LocalizedStringKey, detail: Text? = nil, systemImage: String, tone: Tone = .accent) {
        self.init(Text(titleKey), detail: detail, systemImage: systemImage, tone: tone)
    }

    /// Creates a feature row titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        detail: Text? = nil,
        systemImage: String,
        tone: Tone = .accent
    ) {
        self.init(Text(titleResource), detail: detail, systemImage: systemImage, tone: tone)
    }

    /// Creates a feature row titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, detail: Text? = nil, systemImage: String, tone: Tone = .accent) {
        self.init(Text(title), detail: detail, systemImage: systemImage, tone: tone)
    }

    /// Creates a feature row titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: The benefit or reason, in a few words.
    ///   - detail: More about it, under the title; none by default.
    ///   - systemImage: The SF Symbol that stands for it.
    ///   - tone: The tone the icon is filled in; the accent by default.
    public init(_ title: Text, detail: Text? = nil, systemImage: String, tone: Tone = .accent) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.tone = tone
    }

    @Environment(\.resolvedTheme) private var theme

    /// The row.
    public var body: some View {
        let tokens = theme.components.featureRow
        let roles = tokens.roles
        let layout = theme.sideBySideLayout(
            alignment: .top,
            spacing: tokens.spacing(in: theme),
            stackedSpacing: theme.spacing.small
        )
        layout {
            IconTile(
                Icon(systemImage: systemImage, textStyle: tokens.resolvedIconTextStyle),
                fill: tone,
                in: tokens.resolvedIconShape
            )
            .viewAccessibility(.hidden)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                title
                    .textRole(roles.title)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    detail
                        .textRole(roles.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom()
        .viewAccessibility(FeatureRowLook.accessibility)
    }
}

/// What VoiceOver hears of a feature row: pure value code, which writes nothing to the log.
enum FeatureRowLook {
    /// One element, the title then the detail; the icon is skipped.
    static let accessibility = ViewAccessibility(element: .combined)
}

#Preview("Feature row") {
    ThemesPreview {
        VStack(alignment: .leading) {
            FeatureRow(
                String("Private by design"),
                detail: Text(verbatim: "Messages are sealed on your phone before they leave it."),
                systemImage: "lock.fill"
            )
            FeatureRow(String("Works offline"), systemImage: "wifi.slash", tone: .success)
        }
        .frame(width: 300)
    }
}
