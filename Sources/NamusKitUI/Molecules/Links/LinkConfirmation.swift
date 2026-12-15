import NamusKitCore
import SwiftUI

/// When a link tapped inside a view asks before it opens.
public enum LinkConfirmation: Sendable, Hashable, CaseIterable {
    /// Every web link asks first: for content from people the app doesn't trust, such as a message from someone who
    /// isn't a contact.
    case always
    /// Only a web link whose address could pass for another site asks first: one whose host is written in another
    /// alphabet, or that names a user before an "@". Others open at once.
    case whenUntrusted

    /// The stricter of this and `other`: every link asks where either asks for every link.
    func strictest(_ other: LinkConfirmation?) -> LinkConfirmation {
        self == .always || other == .always ? .always : .whenUntrusted
    }
}

extension View {
    /// Asks before a link tapped inside this view opens, naming the host the link really goes to, with a warning where
    /// its address could pass for another site. Only web links open: a tapped link of any other scheme, such as `tel`,
    /// `file` or `javascript`, does nothing.
    ///
    /// ```swift
    /// MessageText(message.text)
    ///     .confirmsOpeningLinks(message.isFromContact ? .whenUntrusted : .always)
    /// ```
    ///
    /// The question is a confirmation dialog, "Open this link?", which says where the link goes by its host, in the
    /// form a browser reaches and that can't be misread (``LinkDestination``), then the whole address, with "Open" and
    /// "Cancel". Where the host is written in another alphabet, or the address names a user before an "@", the dialog
    /// says so first. VoiceOver reads the dialog as the system reads one: its title, its message and its buttons.
    /// Links open through the `openURL` action around this view, so an app's own handling of web links still applies.
    /// Inside another view that confirms links, such as a ``LinkCard`` in a message that does, the strictest of
    /// the two applies: a tap asks once, in the outer view's dialog, and the link opens through the action around
    /// that view.
    ///
    /// It writes to the log under "ui.link-confirmation": at notice when it asks, with whether the host is in another
    /// alphabet and whether the address names a user; at info when a link opens, with whether it asked, and when a
    /// person cancels; at warning when a link of another scheme is refused. Never the address or the host.
    ///
    /// Don't use it to open the app's own links, such as a help page: those go through the app's `openURL`. Don't rely
    /// on it to block harmful sites: it shows where a link goes, and the person decides.
    ///
    /// - Made of: the environment's `openURL` action, ``LinkDestination`` and a confirmation dialog.
    /// - Used by: ``LinkCard``, and an app's message, comment and profile text with links other people wrote.
    ///
    /// - Parameter confirmation: When links ask first; every web link by default.
    public func confirmsOpeningLinks(_ confirmation: LinkConfirmation = .always) -> some View {
        modifier(LinkConfirmationModifier(confirmation: confirmation))
    }
}

/// Handles the links tapped inside a view: refuses those that aren't web links, and asks before opening the others, as
/// its confirmation says. Inside another, it leaves each link to the one around it, unless it asks where that one would
/// open the link at once; either way the outermost asks the question, so a tap asks once.
private struct LinkConfirmationModifier: ViewModifier {
    let confirmation: LinkConfirmation

    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(\.linkConfirmationAround) private var around
    @EnvironmentLog private var log
    /// The question this confirmation asks, where it's the outermost.
    @State private var question = LinkQuestion()

    func body(content: Content) -> some View {
        let confirmation = confirmation
        let around = around
        let events = LinkConfirmationEvents(log: log)
        let openURL = openURL
        let asked = around?.question ?? question
        content
            .environment(\.openURL, OpenURLAction { url in
                LinkConfirmationLook.handle(
                    url,
                    confirmation: confirmation,
                    around: around?.confirmation,
                    opening: openURL,
                    events: events
                ) { asked.asking = $0 }
            })
            .environment(
                \.linkConfirmationAround,
                LinkConfirmationAround(confirmation: confirmation.strictest(around?.confirmation), question: asked)
            )
            .modifier(LinkQuestionDialog(question: question, isAsking: around == nil, openURL: openURL, events: events))
    }
}

/// The question the outermost link confirmation asks: "Open this link?", with "Open", which opens the link through
/// `openURL`, the action around that confirmation, and "Cancel".
private struct LinkQuestionDialog: ViewModifier {
    /// The question, which every confirmation inside asks through.
    let question: LinkQuestion
    /// Whether this confirmation asks it: the outermost does; one inside another leaves it to that one.
    let isAsking: Bool
    /// The action around the outermost confirmation, which opens a link once a person chooses to.
    let openURL: OpenURLAction
    let events: LinkConfirmationEvents

    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let question = question
        let answers = question.asking.map { destination in
            AskedLink(destination: destination) {
                question.asking = nil
                LinkConfirmationLook.open(destination, with: openURL, events: events)
            } cancel: {
                question.asking = nil
                events.cancelled()
            }
        }
        if isAsking {
            content
                .confirmationDialog(
                    Text(LinkConfirmationLook.title),
                    isPresented: Binding(
                        get: { question.asking != nil },
                        set: { if !$0 { question.asking = nil } }
                    ),
                    titleVisibility: .visible,
                    presenting: answers
                ) { asked in
                    Button(action: asked.open) {
                        Text(LinkConfirmationLook.openWords)
                    }
                    Button(role: .cancel, action: asked.cancel) {
                        Text(LinkConfirmationLook.cancelWords)
                    }
                } message: { asked in
                    Text(verbatim: LinkConfirmationLook.message(for: asked.destination, in: locale))
                }
                .preference(key: AskedLinkKey.self, value: answers)
        } else {
            content
        }
    }
}

/// The question a link confirmation asks, shared with every confirmation inside the outermost one, which presents it.
@MainActor
@Observable
final class LinkQuestion {
    /// Where the link it asks about goes; nil while it asks nothing.
    var asking: LinkDestination?
}

/// The link confirmation around a view: the strictest of the confirmations around it, and the question the
/// outermost of them asks.
struct LinkConfirmationAround: Sendable, Equatable {
    /// When links ask first, as the strictest of the confirmations around says.
    let confirmation: LinkConfirmation
    /// The question the outermost asks, for every confirmation inside it.
    let question: LinkQuestion

    /// The same where both say the same and share the one question, so a redrawn confirmation doesn't update the
    /// views inside it.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.confirmation == rhs.confirmation && lhs.question === rhs.question
    }
}

extension EnvironmentValues {
    /// The link confirmation around a view; nil where there's none.
    @Entry var linkConfirmationAround: LinkConfirmationAround?
}

/// The question a link confirmation is asking, with what its buttons do: what the dialog shows, reported as the kit's
/// applied accessibility is, so a test answers it as a person would. Nothing in an app reads it.
struct AskedLink {
    /// Where the link goes.
    let destination: LinkDestination
    /// What "Open" does.
    let open: @MainActor () -> Void
    /// What "Cancel" does.
    let cancel: @MainActor () -> Void
}

/// The question the outermost link confirmation in a part of the view tree is asking; nil where it asks nothing.
struct AskedLinkKey: PreferenceKey {
    static var defaultValue: AskedLink? {
        nil
    }

    static func reduce(value: inout AskedLink?, nextValue: () -> AskedLink?) {
        value = value ?? nextValue()
    }
}

/// What a tapped link does, and the words of the question it asks.
enum LinkConfirmationLook {
    /// What happens to a tapped link.
    enum Decision: Equatable {
        /// It does nothing: it isn't a web link with a host a browser could reach.
        case refuse
        /// It opens at once.
        case open(LinkDestination)
        /// It asks first, naming where it goes.
        case ask(LinkDestination)
        /// It goes to the confirmation around the view, which decides as it would.
        case passOn
    }

    /// What happens to `url` tapped in a view that confirms links as `confirmation` says.
    static func decision(for url: URL, confirmation: LinkConfirmation) -> Decision {
        guard let destination = LinkDestination(url: url) else { return .refuse }
        switch confirmation {
        case .always:
            return .ask(destination)
        case .whenUntrusted:
            return isUntrusted(destination) ? .ask(destination) : .open(destination)
        }
    }

    /// What happens to `url` tapped in a view that confirms links as `confirmation` says, inside confirmations whose
    /// strictest says `around`: it's theirs, so a tap asks once, unless this one asks where they'd open it at once.
    static func decision(for url: URL, confirmation: LinkConfirmation, around: LinkConfirmation?) -> Decision {
        guard let around else { return decision(for: url, confirmation: confirmation) }
        let own = decision(for: url, confirmation: confirmation)
        guard case .ask(let destination) = own, decision(for: url, confirmation: around) == .open(destination) else {
            return .passOn
        }
        return own
    }

    /// Whether `destination`'s address could pass for another site: its host is in another alphabet, or it names a
    /// user before an "@".
    static func isUntrusted(_ destination: LinkDestination) -> Bool {
        destination.hasPunycodeHost || destination.hasUserInfo
    }

    /// What a tap on `url` does: refuses it, opens it through `openURL`, the action around the view, or hands its
    /// destination to `ask`, writing which to `events`; inside the confirmations `around` it, it passes the link on
    /// through `openURL`, theirs, writing nothing, unless it asks. A link opened at once and one opened after asking
    /// both go through `openURL`, so an app's own handling of web links applies to both.
    @MainActor
    static func handle(
        _ url: URL,
        confirmation: LinkConfirmation,
        around: LinkConfirmation? = nil,
        opening openURL: OpenURLAction,
        events: LinkConfirmationEvents,
        ask: (LinkDestination) -> Void
    ) -> OpenURLAction.Result {
        switch decision(for: url, confirmation: confirmation, around: around) {
        case .passOn:
            openURL(url)
            return .handled
        case .refuse:
            events.refused()
            return .handled
        case .open(let destination):
            events.opened(asked: false)
            openURL(destination.url)
            return .handled
        case .ask(let destination):
            events.asked(destination)
            ask(destination)
            return .handled
        }
    }

    /// What "Open" does: writes that the link opened after asking, then opens it through `openURL`.
    @MainActor
    static func open(_ destination: LinkDestination, with openURL: OpenURLAction, events: LinkConfirmationEvents) {
        events.opened(asked: true)
        openURL(destination.url)
    }

    /// "Open this link?": the question's title.
    static var title: LocalizedStringResource {
        LocalizedStringResource(
            "Open this link?",
            bundle: #bundle,
            comment: "The title of a question asked before a link someone sent opens in the browser."
        )
    }

    /// "Open": the button that opens the link.
    static var openWords: LocalizedStringResource {
        LocalizedStringResource(
            "link-confirmation.open",
            defaultValue: "Open",
            bundle: #bundle,
            comment: "The button that opens a link in the browser, in a question asked before it opens: a verb."
        )
    }

    /// "Cancel", the kit's shared word: the button that leaves the link unopened.
    static var cancelWords: LocalizedStringResource {
        KitWords.cancel
    }

    /// The question's words in `locale`: any warnings, then where the link goes by its host, then its whole address,
    /// each in a paragraph of its own.
    static func message(for destination: LinkDestination, in locale: Locale) -> String {
        let words = (warnings(for: destination) + [goesTo(destination.host)]).map { resource in
            var resource = resource
            resource.locale = locale
            return String(localized: resource)
        }
        return (words + [destination.displayString]).joined(separator: "\n\n")
    }

    /// "It goes to example.com.": the host the link really reaches.
    static func goesTo(_ host: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "It goes to \(host).",
            bundle: #bundle,
            comment: "In a question asked before a link opens: the website it really goes to, such as example.com."
        )
    }

    /// The warnings about `destination`'s address, in the order the question says them.
    static func warnings(for destination: LinkDestination) -> [LocalizedStringResource] {
        var warnings: [LocalizedStringResource] = []
        if destination.hasPunycodeHost {
            warnings.append(LocalizedStringResource(
                "This address is written in another alphabet, so it can look like a site you know.",
                bundle: #bundle,
                comment: """
                    A warning before a link opens, when the website's name uses letters from another alphabet that \
                    can look like familiar ones.
                    """
            ))
        }
        if destination.hasUserInfo {
            warnings.append(LocalizedStringResource(
                "This address has a name before an @, which can hide the site it really goes to.",
                bundle: #bundle,
                comment: """
                    A warning before a link opens, when the address has a user name and an @ sign before the website, \
                    a trick to make it look like another site.
                    """
            ))
        }
        return warnings
    }
}

/// What a link confirmation writes to the log, under "ui.link-confirmation": the questions it asks and what people
/// answer, links it opens at once, and links it refuses. Never the address or the host.
struct LinkConfirmationEvents: Sendable {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.link-confirmation"

    /// Events written to `log`, under the link confirmation's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// It asked before opening a link to `destination`: whether its host is in another alphabet, and whether it names
    /// a user.
    func asked(_ destination: LinkDestination) {
        log.notice("asked punycode=\(destination.hasPunycodeHost) userInfo=\(destination.hasUserInfo)")
    }

    /// A link opened: after asking, when a person chose "Open", or at once.
    func opened(asked: Bool) {
        log.info("opened asked=\(asked)")
    }

    /// A person cancelled the question, leaving the link unopened.
    func cancelled() {
        log.info("cancelled")
    }

    /// A tapped link wasn't a web link, and did nothing.
    func refused() {
        log.warning("refused")
    }
}

#Preview("Link confirmation") {
    ThemesPreview {
        Text((try? AttributedString(markdown: "Read [the guide](https://example.com/guide) first.")) ?? "")
            .confirmsOpeningLinks()
    }
}
