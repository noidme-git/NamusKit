import Foundation

/// The renderer's own words, in its String Catalog: what it shows where a definition gives no words of its own.
enum RendererStrings {
    /// Read for a node the renderer can't draw.
    static let couldNotShow = LocalizedStringResource(
        "Couldn't show this",
        bundle: #bundle,
        comment: "VoiceOver label of the placeholder drawn where part of a screen couldn't be shown."
    )
    /// Shown when an action was refused and its definition doesn't say what to do.
    static let unavailable = LocalizedStringResource(
        "This action isn't available",
        bundle: #bundle,
        comment: "Message shown when the app refused an action, such as one it isn't allowed to run."
    )
    /// Shown when an action or a load failed and its definition doesn't say what to do.
    static let failed = LocalizedStringResource(
        "That didn't work",
        bundle: #bundle,
        comment: "Message shown when an action or loading content failed."
    )
    /// Shown when the app's definition couldn't be loaded.
    static let couldNotStart = LocalizedStringResource(
        "This app couldn't start",
        bundle: #bundle,
        comment: "Title shown when the app's screens couldn't be loaded."
    )
    /// The button that tries again.
    static let tryAgain = LocalizedStringResource(
        "Try Again",
        bundle: #bundle,
        comment: "Button that loads something again after it failed."
    )
    /// The title of the question asked before a link leaves the app.
    static let openLinkTitle = LocalizedStringResource(
        "Open link?",
        bundle: #bundle,
        comment: "Title of the question asked before opening a link outside the app."
    )
    /// The button that opens the link.
    static let open = LocalizedStringResource(
        "Open",
        bundle: #bundle,
        comment: "Button that confirms opening a link outside the app."
    )
    /// The button that cancels.
    static let cancel = LocalizedStringResource(
        "Cancel",
        bundle: #bundle,
        comment: "Button that cancels opening a link outside the app."
    )
    /// The button that closes a message.
    static let done = LocalizedStringResource(
        "OK",
        bundle: #bundle,
        comment: "Button that closes a message."
    )

    /// The message under "Open link?", naming the site the link opens.
    static func leavesApp(to host: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Leaves the app to open \(host)",
            bundle: #bundle,
            comment: "Message asking to confirm opening a link outside the app. The argument is the site's name."
        )
    }
}
