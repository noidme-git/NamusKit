import Foundation

/// The app manifest, `app.namus.json`: what the app is, how it's navigated, and every way it reaches outside itself.
///
/// The manifest is the one place an app declares its backends, links, image hosts, deep links and the capabilities
/// it uses. Nothing outside these lists can be reached, so they're also what App Review is shown.
public struct AppManifest: Hashable, Sendable {
    /// Where the app's words are.
    public struct Strings: Hashable, Sendable {
        /// The String Catalog's table, such as `Namus`: the file `<table>.xcstrings` in the project.
        public let table: String
        /// The locales every key must be translated into, such as `en` and `hi`.
        public let locales: [String]
    }

    /// The themes the app may show.
    public struct Themes: Hashable, Sendable {
        /// The theme shown unless the person chooses another.
        public let defaultTheme: Identifier
        /// The themes `theme.choose` may switch to.
        public let choices: [Identifier]
    }

    /// One tab of a tab bar.
    public struct Tab: Hashable, Sendable {
        /// The tab's identifier, for `navigate.tab`.
        public let id: Identifier
        /// The tab's title.
        public let title: LocalizedText
        /// The SF Symbol shown for it.
        public let systemImage: String
        /// The screen at the tab's root.
        public let root: Identifier
        /// A formula giving the tab's badge; nil for none.
        public let badge: Formula?
        /// Whether the tab is the system's search tab.
        public let isSearch: Bool
    }

    /// How the app's screens are reached from its root.
    public enum Navigation: Hashable, Sendable {
        /// One navigation stack, starting at a root screen.
        case stack(root: Identifier)
        /// A tab bar, each tab with its own stack.
        case tabs([Tab])
    }

    /// The network path a backend's requests take.
    public enum Route: String, Hashable, Sendable, CaseIterable {
        /// Straight to the backend.
        case direct
        /// Through a private route that hides the device's address, never falling back to a direct one.
        case `private`
        /// Direct or private, as a switch the app owns in Swift decides.
        case switchable
    }

    /// A server the app talks to.
    public struct Backend: Hashable, Sendable {
        /// The `https` URL every endpoint's path is added to, ending in `/`.
        public let baseURL: URL
        /// The name of the credential the app's Swift attaches; nil for none. Credentials never live in a definition.
        public let credential: Identifier?
        /// The network path requests take.
        public let route: Route
        /// How fast writes may go; nil for no pacing.
        public let writeBudget: WriteBudget?
        /// Whether the backend may be sent sensitive values.
        public let allowsSensitive: Bool
    }

    /// A web address the app may open, with typed parameters.
    public struct Link: Hashable, Sendable {
        /// The `https` address, with `{name}` where each parameter goes as one percent-encoded segment.
        public let template: String
        /// The parameters by name.
        public let parameters: [Identifier: ParameterKind]
        /// Where the link opens.
        public let destination: Destination
    }

    /// A deep link: a URL pattern that opens a screen with parameters taken from the URL.
    public struct DeepLink: Hashable, Sendable {
        /// The pattern, such as `shop://product/{productID}`.
        public let pattern: String
        /// The screen it opens.
        public let screen: Identifier
        /// A question the person answers before the screen opens; nil to open it at once.
        public let confirmation: LocalizedText?

        /// The names in braces in the pattern, in order.
        public var parameterNames: [String] {
            pattern.split(separator: "{").dropFirst().compactMap { part in
                part.firstIndex(of: "}").map { String(part[..<$0]) }
            }
        }
    }

    /// The format the manifest is written in.
    public let version: FormatVersion
    /// The app's identifier.
    public let id: Identifier
    /// The oldest renderer that can run the app.
    public let minimumRenderer: FormatVersion
    /// Where the app's words are.
    public let strings: Strings
    /// The themes the app may show.
    public let themes: Themes
    /// How screens are reached.
    public let navigation: Navigation
    /// The app's state, by key.
    public let state: [Identifier: StateDeclaration]
    /// The capabilities the app uses. A capability not listed here is refused.
    public let capabilities: [QualifiedName]
    /// The servers the app talks to, by identifier.
    public let backends: [Identifier: Backend]
    /// The hosts images may load from.
    public let imageHosts: [String]
    /// The web addresses the app may open, by identifier.
    public let links: [Identifier: Link]
    /// The deep links that open screens.
    public let deepLinks: [DeepLink]
    /// The settings file's identifier; nil when the app has no settings.
    public let settings: Identifier?
}

extension AppManifest.Backend {
    /// How fast writes may go: a burst, then a steady refill, as a token bucket paces them. Written in the manifest
    /// as `"writeBudget": {"burst": 20, "refillPerSecond": 2}`.
    public struct WriteBudget: Hashable, Sendable {
        /// How many writes may go at once.
        public let burst: Int
        /// How many writes per second may follow.
        public let refillPerSecond: Double
    }
}

extension AppManifest.Link {
    /// What a link parameter holds.
    public enum ParameterKind: String, Hashable, Sendable, CaseIterable {
        /// An identifier.
        case id
        /// Text.
        case string
    }

    /// Where the link opens.
    public enum Destination: String, Hashable, Sendable, CaseIterable {
        /// In the app.
        case inApp
        /// In the browser.
        case browser
    }
}
