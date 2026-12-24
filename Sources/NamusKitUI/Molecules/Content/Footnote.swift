import NamusKitCore
import SwiftUI

/// One short line under a control or a section, such as why a setting matters, with the full explanation one tap away
/// in a sheet.
///
/// ```swift
/// Footnote(
///     "Only people you've chatted with can call you.",
///     learnMore: Text("Calls from people you haven't chatted with are silenced and listed under Calls…")
/// )
/// Footnote("Changes apply to new messages only.")
/// ```
///
/// The line is in the footnote role unless the ``FootnoteTokens`` say otherwise, and wraps rather than being cut
/// short. Given `learnMore`, a "Learn More" button follows it, a ``TextButtonStyle`` button in the accent, which
/// takes taps over at least ``HitArea/minimumSize``, shows the theme's focus ring under a keyboard and answers to its
/// words in Voice Control. It opens a sheet with the full explanation, which scrolls when it's long, and a "Done"
/// button to close it, on the theme's ``SurfaceRole/sheet`` surface: the kit's sheet chrome, the one a
/// ``SheetTemplate`` stands on, at half the screen's height or the whole, the whole at accessibility text sizes.
///
/// VoiceOver reads the line, then the button; in the sheet, "Done", then the explanation, and its escape closes the
/// sheet as "Done" does.
///
/// It writes to the log under "ui.footnote": at info each tap on "Learn More", and at notice as the sheet shows and as
/// it's dismissed. Never its words.
///
/// Don't put more than a line or two in it: the rest belongs in `learnMore`. Don't use it for an error about what
/// someone typed: that's a ``FormField``'s message, tied to its input.
///
/// - Made of: the line in a text role, a button in ``TextButtonStyle``, and the kit's sheet chrome with the explanation
///   and a "Done" button in ``TextButtonStyle``.
/// - Used by: ``PermissionPrompt``, under its reasons,
///   ``LocationPicker``, where location is turned off, and an app's settings, permission and form screens, under a
///   control or a section.
public struct Footnote: View {
    private let text: Text
    private let learnMore: Text?

    /// Creates a footnote from a localized string in the app's main bundle.
    public init(_ key: LocalizedStringKey, learnMore: Text? = nil) {
        self.init(Text(key), learnMore: learnMore)
    }

    /// Creates a footnote from a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ resource: LocalizedStringResource, learnMore: Text? = nil) {
        self.init(Text(resource), learnMore: learnMore)
    }

    /// Creates a footnote from a string shown as it is.
    @_disfavoredOverload
    public init<Words: StringProtocol>(_ words: Words, learnMore: Text? = nil) {
        self.init(Text(words), learnMore: learnMore)
    }

    /// Creates a footnote from a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - text: The short line.
    ///   - learnMore: The full explanation, shown in a sheet from a "Learn More" button; none, the default, for no
    ///     button.
    public init(_ text: Text, learnMore: Text? = nil) {
        self.text = text
        self.learnMore = learnMore
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isShowingMore = false

    /// The footnote.
    public var body: some View {
        let tokens = theme.components.footnote
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            text
                .textRole(tokens.resolvedTextRole)
                .fixedSize(horizontal: false, vertical: true)
            if let learnMore {
                Button {
                    FootnoteLook.learnMore($isShowingMore, events: FootnoteEvents(log: log))
                } label: {
                    Text(FootnoteLook.learnMore)
                }
                .buttonStyle(TextButtonStyle())
                .sheet(isPresented: $isShowingMore) {
                    FootnoteSheet(explanation: learnMore)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom()
    }
}

/// The sheet with a footnote's full explanation, untitled, and a "Done" button that closes it: the kit's sheet chrome,
/// written under the footnote's category as it shows and goes, however it closed.
struct FootnoteSheet: View {
    let explanation: Text

    @EnvironmentLog private var log

    var body: some View {
        SheetChrome(
            title: nil,
            closeWords: FootnoteLook.done,
            detents: [.medium, .large],
            onShown: { _ in FootnoteEvents(log: log).sheetShown() },
            onClosed: { _ in FootnoteEvents(log: log).sheetDismissed() },
            content: {
                explanation
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textMarkRoom()
            }
        )
    }
}

/// A footnote's words, and what its button does.
enum FootnoteLook {
    /// "Learn More": the button that opens the full explanation.
    static var learnMore: LocalizedStringResource {
        LocalizedStringResource(
            "Learn More",
            bundle: #bundle,
            comment: """
                A button after a short note under a setting or a form; \
                it opens a sheet with the full explanation.
                """
        )
    }

    /// "Done": the button that closes the sheet with the full explanation.
    static var done: LocalizedStringResource {
        LocalizedStringResource(
            "footnote.done",
            defaultValue: "Done",
            bundle: #bundle,
            comment: "The button that closes a sheet explaining a note under a setting or a form: Done, as in finished."
        )
    }

    /// What a tap on "Learn More" does: writes it to `events`, then shows the sheet.
    static func learnMore(_ isShowingMore: Binding<Bool>, events: FootnoteEvents) {
        events.learnMoreTapped()
        isShowingMore.wrappedValue = true
    }
}

/// What a footnote writes to the log, under "ui.footnote": a tap on "Learn More", and its sheet showing and going.
struct FootnoteEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.footnote"

    /// Events written to `log`, under the footnote's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped "Learn More".
    func learnMoreTapped() {
        log.info("learnMoreTapped")
    }

    /// The sheet with the full explanation appeared.
    func sheetShown() {
        log.notice("sheetShown")
    }

    /// The sheet with the full explanation went: closed with "Done" or VoiceOver's escape, swiped away, or gone with
    /// its screen.
    func sheetDismissed() {
        log.notice("sheetDismissed")
    }
}

#Preview("Footnote") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Footnote(
                String("Only people you've chatted with can call you."),
                learnMore: Text(verbatim: "Calls from anyone else are silenced and listed under Calls.")
            )
            Footnote(String("Changes apply to new messages only."))
        }
        .frame(width: 300)
    }
}
