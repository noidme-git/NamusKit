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
    ///
    /// It writes to the log under "ui.link-confirmation": at notice when it asks, with whether the host is in another
    /// alphabet and whether the address names a user; at info when a link opens, with whether it asked, and when a
    /// person cancels; at warning when a link of another scheme is refused. Never the address or the host.
    ///
    /// Don't use it to open the app's own links, such as a help page: those go through the app's `openURL`. Don't rely
    /// on it to block harmful sites: it shows where a link goes, and the person decides.
    ///
    /// - Made of: the environment's `openURL` action, ``LinkDestination`` and a confirmation dialog.
    /// - Used by: an app's message, comment and profile text with links other people wrote.
    ///
    /// - Parameter confirmation: When links ask first; every web link by default.
    public func confirmsOpeningLinks(_ confirmation: LinkConfirmation = .always) -> some View {
        modifier(LinkConfirmationModifier(confirmation: confirmation))
    }
}

/// Handles the links tapped inside a view: refuses those that aren't web links, and asks before opening the others, as
/// its confirmation says.
private struct LinkConfirmationModifier: ViewModifier {
    let confirmation: LinkConfirmation

    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @State private var asking: LinkDestination?

    func body(content: Content) -> some View {
        let confirmation = confirmation
        let events = LinkConfirmationEvents(log: log)
        let openURL = openURL
        let asking = $asking
        content
            .environment(\.openURL, OpenURLAction { url in
                LinkConfirmationLook.handle(url, confirmation: confirmation, opening: openURL, events: events) {
                    asking.wrappedValue = $0
                }
            })
            .confirmationDialog(
                Text(LinkConfirmationLook.title),
                isPresented: Binding(
                    get: { asking.wrappedValue != nil },
                    set: { if !$0 { asking.wrappedValue = nil } }
                ),
                titleVisibility: .visible,
                presenting: self.asking
            ) { destination in
                Button {
                    LinkConfirmationLook.open(destination, with: openURL, events: events)
                } label: {
                    Text(LinkConfirmationLook.openWords)
                }
                Button(role: .cancel) {
                    events.cancelled()
                } label: {
                    Text(LinkConfirmationLook.cancelWords)
                }
            } message: { destination in
                Text(verbatim: LinkConfirmationLook.message(for: destination, in: locale))
            }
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

    /// Whether `destination`'s address could pass for another site: its host is in another alphabet, or it names a
    /// user before an "@".
    static func isUntrusted(_ destination: LinkDestination) -> Bool {
        destination.hasPunycodeHost || destination.hasUserInfo
    }

    /// What a tap on `url` does: refuses it, opens it through `openURL`, the action around the view, or hands its
    /// destination to `ask`, writing which to `events`. A link opened at once and one opened after asking both go
    /// through `openURL`, so an app's own handling of web links applies to both.
    @MainActor
    static func handle(
        _ url: URL,
        confirmation: LinkConfirmation,
        opening openURL: OpenURLAction,
        events: LinkConfirmationEvents,
        ask: (LinkDestination) -> Void
    ) -> OpenURLAction.Result {
        switch decision(for: url, confirmation: confirmation) {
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

    /// "Cancel": the button that leaves the link unopened.
    static var cancelWords: LocalizedStringResource {
        LocalizedStringResource(
            "link-confirmation.cancel",
            defaultValue: "Cancel",
            bundle: #bundle,
            comment: "The button that closes a question asked before a link opens, leaving the link unopened."
        )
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
