import NamusKitCore
import SwiftUI

/// A short string people copy, such as a coupon code or an order ID: its characters, one width each, and a button that
/// puts it on the pasteboard.
///
/// The string is drawn as it is, in the theme's type with every character one width, sized by the body style unless
/// ``CopyableTextTokens`` give another, and it wraps rather than being cut short. Beside it, the kit's borderless
/// ``IconButton`` copies it; for a couple of seconds after, the button shows a checkmark in the success tone, the
/// theme's success haptic plays, and VoiceOver announces "Copied". A tap swaps the copy symbol for the checkmark with
/// the system's replace effect, or with a fade where motion is reduced. The string goes on this device's pasteboard
/// only, never synced to the person's other devices, and on iOS it leaves the pasteboard after two minutes, as
/// everything the kit copies does: long enough to paste it into a message or a form, short enough that it doesn't
/// linger for other apps. The Mac's pasteboard has no such limit and keeps it until something else is copied.
///
/// ```swift
/// CopyableText("SAVE10")
/// CopyableText(order.reference, label: Text("Order ID"))
/// ```
///
/// VoiceOver reads it as one button: the app's label, such as "Order ID", with the string as its value, or the string
/// alone; activating it copies. Voice Control answers to "Copy" and to the label. The button shows the theme's focus
/// ring under a keyboard.
///
/// It writes to the log under "ui.copyable-text": at info when a person copies it. Never the string.
///
/// Don't use it for a secret, such as a password or a recovery phrase: other apps can read the pasteboard. Don't use
/// it for long text people read: that's selectable text.
///
/// - Made of: the string in the body text role with every character one width, and an ``IconButton`` that copies it.
/// - Used by: ``PromotionList``'s codes, and an app's coupon codes, order and payment references, links to share and
///   account IDs.
public struct CopyableText: View {
    private let text: String
    private let label: Text?

    /// Creates a copyable string.
    ///
    /// - Parameters:
    ///   - text: The string to show and copy, as it is.
    ///   - label: What the string is, such as "Order ID", for VoiceOver and Voice Control; none by default, when the
    ///     words around it say so.
    public init(_ text: String, label: Text? = nil) {
        self.text = text
        self.label = label
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.pasteboard) private var pasteboard
    @Environment(\.announcer) private var announcer
    @Environment(\.viewClock) private var clock
    @EnvironmentLog private var log
    @State private var copies = 0
    @State private var isShowingCopied = false

    /// The string and its copy button.
    public var body: some View {
        let tokens = theme.components.copyableText
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            Text(verbatim: text)
                .textLook(TextLook(.body, textStyle: tokens.textStyle))
                .monospaced()
                .fixedSize(horizontal: false, vertical: true)
            IconButton(
                title: CopyableTextLook.copyName,
                systemImage: CopyableTextLook.symbol(isShowingCopied: isShowingCopied, tokens: tokens),
                style: .borderless(CopyableTextLook.tone(isShowingCopied: isShowingCopied, tokens: tokens)),
                role: nil,
                action: copy
            )
            .controlSize(.small)
            .motionSymbolSwap()
        }
        .viewAccessibility(CopyableTextLook.accessibility(text: text, label: label)) { (_: CopyableTextLook.Copy) in
            copy()
        }
        .haptic(.success, trigger: copies)
        .task(id: copies) {
            guard copies > 0 else { return }
            if await CopyableTextLook.settles(stopwatch: clock.stopwatch()) {
                isShowingCopied = false
            }
        }
    }

    /// Copies the string, writes it, shows the checkmark and announces it.
    private func copy() {
        CopyableTextLook.copy(
            text,
            to: pasteboard,
            events: CopyableTextEvents(log: log),
            announcer: announcer,
            locale: locale
        )
        isShowingCopied = true
        copies += 1
    }
}

/// What a copyable text shows, what VoiceOver hears of it, and what copying does.
enum CopyableTextLook {
    /// The one action activating a copyable text runs.
    enum Copy: Hashable, Sendable {
        /// Copy the string.
        case copy
    }

    /// The copy button's symbol, unless the tokens give another.
    static let copySymbol = "doc.on.doc"
    /// The symbol it shows once it has copied, unless the tokens give another.
    static let copiedSymbol = "checkmark"
    /// How long the button shows it has copied before it's a copy button again.
    static let copiedFor: Duration = .seconds(2)

    /// The button's symbol: a checkmark while it shows it has copied, else the copy symbol.
    static func symbol(isShowingCopied: Bool, tokens: CopyableTextTokens) -> String {
        isShowingCopied ? tokens.copiedSymbol ?? copiedSymbol : tokens.copySymbol ?? copySymbol
    }

    /// The button's tone: the tokens' copied tone, success by default, while it shows it has copied, else the accent.
    static func tone(isShowingCopied: Bool, tokens: CopyableTextTokens) -> Tone {
        isShowingCopied ? tokens.copiedTone ?? .success : .accent
    }

    /// What VoiceOver hears of it: one button, the app's label with the string as its value, or the string alone,
    /// which copies when activated; Voice Control answers to "Copy" and to the label.
    static func accessibility(text: String, label: Text?) -> ViewAccessibility {
        let string = ViewAccessibility.Words.given(Text(verbatim: text))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(label.map(ViewAccessibility.Words.given) ?? string),
            value: label == nil ? nil : string,
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Copy.copy),
            inputLabels: [.given(copyName)] + (label.map { [.given($0)] } ?? [])
        )
    }

    /// Puts `text` on `pasteboard`, writes that it did to `events`, never the text, and announces "Copied" through
    /// `announcer`, in `locale`.
    @MainActor
    static func copy(
        _ text: String,
        to pasteboard: Pasteboard,
        events: CopyableTextEvents,
        announcer: Announcer,
        locale: Locale
    ) {
        pasteboard.copy(text)
        events.copied()
        announcer.announce(SpokenTitle.resource(copiedWords).resolved(in: locale))
    }

    /// Waits on `stopwatch` for as long as the button shows it has copied: true once that has passed, false where the
    /// wait was cancelled, as it is when people copy again first.
    static func settles(stopwatch: Stopwatch) async -> Bool {
        do {
            try await stopwatch.sleep(for: copiedFor)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    /// "Copy": the copy button's name, the kit's one word for copying.
    static var copyName: Text {
        Text(KitWords.copy)
    }

    /// "Copied": what VoiceOver announces once the string is on the pasteboard.
    static var copiedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Copied",
            bundle: #bundle,
            comment: "What VoiceOver announces once a coupon code, an ID or a link is copied to the pasteboard."
        )
    }
}

/// What a copyable text writes to the log, under "ui.copyable-text": a person copying it. Never the string.
struct CopyableTextEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.copyable-text"

    /// Events written to `log`, under the copyable text's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person copied the string.
    func copied() {
        log.info("copied")
    }
}

#Preview("Copyable text") {
    ThemesPreview {
        CopyableText(String("SAVE10"))
        CopyableText(String("ORD-4821-9930"), label: Text(verbatim: "Order ID"))
    }
}
