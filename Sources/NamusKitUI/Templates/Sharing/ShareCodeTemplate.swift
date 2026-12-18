import NamusKitCore
import SwiftUI

/// The screen where people share a way to reach them: their code for others to scan, the link it holds, and a way to
/// scan someone else's.
///
/// In the middle of the screen, at the readable width, the template draws who the code is for, the app's code on the
/// theme's card surface, and the link under it; then sharing and scanning side by side, or one over the other where
/// they don't fit, as at accessibility text sizes, in ``SecondaryButtonStyle``; and last, where the app offers it, a
/// reset that makes a new code and link. A reset can't be undone, so the template asks first, in the app's words, with
/// a Cancel. Each part is a slot the app fills or leaves out:
///
/// - `code`: the code people scan, such as a ``QRCodeImage`` of the link.
/// - `header`: who the code is for, such as a name and a photo.
/// - `link`: the link the code holds, which people can copy, such as a ``CopyableText``, which writes its own copies.
/// - `share`: a way to send the link, such as a `ShareLink`.
/// - `scan`: a button that opens the app's scanner.
/// - `resetTitle`, `resetMessage` and `reset`: the reset's words, such as "Reset Link", what it does, such as "Your old
///   link and code stop working", and the app's reset, which can wait on the app's server and throw where it fails.
///   Without a title and a reset, there's no reset.
///
/// ```swift
/// ShareCodeTemplate(
///     resetTitle: Text("Reset Link"),
///     resetMessage: Text("Your old link and code stop working.")
/// ) {
///     QRCodeImage(invite.link.absoluteString, label: Text("Your code"))
/// } header: {
///     ProfileHeader(profile)
/// } link: {
///     CopyableText(invite.link.absoluteString, label: Text("Link"))
/// } share: {
///     ShareLink(item: invite.link)
/// } scan: {
///     Button("Scan a Code", systemImage: "qrcode.viewfinder") { isScanning = true }
/// } reset: {
///     try await invite.reset()
/// }
/// ```
///
/// The reset asks in the system's dialog, with its title and the app's message both shown, and runs the app's reset
/// once people confirm it, in a task of its own, so a screen that goes while it runs doesn't cut it short. While it
/// runs, the reset button waits. A reset that fails is written; the app tells people why, in its own words, such as in
/// a toast. Throw a `CancellationError` where the app stopped the reset itself, which isn't a failure.
///
/// VoiceOver reads the template as a container: who it's for, the code by its own label, the link, the share and scan
/// buttons, and the reset. The template writes to the log under "ui.share-code-template": at notice when it appears
/// and goes; at info each tap on share or scan and each reset people confirm; and at error a reset that failed, with
/// the error's type and case. Never the code, the link or the app's words. A share or scan button the app styles
/// itself isn't drawn or written by the template.
///
/// Don't use it to check a contact's security code, which is a ``SecurityCodeCard``.
///
/// - Made of: the template frame on the theme's background, the templates' centred column, the code on the theme's
///   card surface, buttons in ``SecondaryButtonStyle``, and a reset in ``TextButtonStyle`` that asks first.
/// - Used by: an app's invite, add-contact and profile code screens, and pairing a device.
public struct ShareCodeTemplate<Code: View, Header: View, LinkContent: View, Share: View, Scan: View>: View {
    private let resetTitle: Text?
    private let resetMessage: Text?
    private let code: Code
    private let header: Header
    private let link: LinkContent
    private let share: Share
    private let scan: Scan
    private let reset: (@MainActor () async throws -> Void)?

    /// Whether the template is asking people to confirm a reset.
    @State private var isConfirmingReset = false
    /// Whether the app's reset is running: the reset button waits until it ends.
    @State private var isResetting = false

    /// Creates a share-code screen.
    ///
    /// - Parameters:
    ///   - resetTitle: The reset's words, such as "Reset Link", on its button and on the action that confirms it; none
    ///     by default, for no reset.
    ///   - resetMessage: What a reset does, asked before it runs, such as "Your old link and code stop working"; none
    ///     by default.
    ///   - code: The code people scan, on the theme's card surface.
    ///   - header: Who the code is for; none by default.
    ///   - link: The link the code holds, to copy; none by default.
    ///   - share: A way to send the link, such as a `ShareLink`; none by default.
    ///   - scan: A button that opens the app's scanner; none by default.
    ///   - reset: The app's reset, once people confirm it, which can wait and throw; none by default, for no reset.
    public init(
        resetTitle: Text? = nil,
        resetMessage: Text? = nil,
        @ViewBuilder code: () -> Code,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder link: () -> LinkContent = { EmptyView() },
        @ViewBuilder share: () -> Share = { EmptyView() },
        @ViewBuilder scan: () -> Scan = { EmptyView() },
        reset: (@MainActor () async throws -> Void)? = nil
    ) {
        self.resetTitle = resetTitle
        self.resetMessage = resetMessage
        self.code = code()
        self.header = header()
        self.link = link()
        self.share = share()
        self.scan = scan()
        self.reset = reset
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The share-code screen.
    public var body: some View {
        TemplateScreen(ShareCodeTemplateEvents.self) { arrangement in
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                VStack(spacing: theme.spacing.xLarge) {
                    header
                    code
                        .padding(theme.spacing.large)
                        .surface(.card)
                    link
                    ShareCodeActions(share: share, scan: scan)
                    if let resetTitle, let reset {
                        resetButton(resetTitle, reset: reset)
                    }
                }
                .padding(.vertical, theme.spacing.xLarge)
            }
        }
    }

    /// The reset, in the danger tone, which asks people to confirm it, in the app's words, before the app's reset
    /// runs: the system's dialog, from the button, with its title and message shown and a Cancel. The button waits
    /// while a reset runs.
    private func resetButton(_ title: Text, reset: @escaping @MainActor () async throws -> Void) -> some View {
        Button(role: .destructive) {
            isConfirmingReset = true
        } label: {
            title
        }
        .buttonStyle(TextButtonStyle())
        .disabled(isResetting)
        .confirmationDialog(title, isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button(role: .destructive) {
                ShareCodeTemplateLook.reset($isResetting, events: ShareCodeTemplateEvents(log: log), reset: reset)
            } label: {
                title
            }
        } message: {
            if let resetMessage {
                resetMessage
            }
        }
    }
}

/// Sharing and scanning, side by side where they fit and one over the other where they don't, each written as people
/// tap it.
private struct ShareCodeActions<Share: View, Scan: View>: View {
    let share: Share
    let scan: Scan

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let events = ShareCodeTemplateEvents(log: log)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: theme.spacing.medium) {
                actions(events)
            }
            VStack(spacing: theme.spacing.small) {
                actions(events)
            }
        }
    }

    @ViewBuilder
    private func actions(_ events: ShareCodeTemplateEvents) -> some View {
        share
            .buttonStyle(ShareCodeActionStyle(action: .share, events: events))
        scan
            .buttonStyle(ShareCodeActionStyle(action: .scan, events: events))
    }
}

/// Draws a share or scan button in ``SecondaryButtonStyle``, and writes which it was before its own action runs.
///
/// A primitive style, so it sees every way a button runs: a tap, VoiceOver, Voice Control, a keyboard.
private struct ShareCodeActionStyle: PrimitiveButtonStyle {
    let action: ShareCodeTemplateLook.Action
    let events: ShareCodeTemplateEvents

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            ShareCodeTemplateLook.run(action, events: events, perform: configuration.trigger)
        } label: {
            configuration.label
        }
        .buttonStyle(.secondary)
    }
}

/// A share-code screen's rules: what a tap on share or scan writes, and what confirming a reset does from start to end.
/// Pure value code, but for the reset it runs and the events it's handed.
enum ShareCodeTemplateLook {
    /// A button the template writes as people tap it.
    enum Action: Hashable, Sendable {
        /// The app's way to send the link.
        case share
        /// The app's scanner.
        case scan
    }

    /// Runs a tap on `action`: writes it to `events`, then runs the button's own action, `perform`, which is SwiftUI's
    /// trigger for the button and so isn't isolated to the main actor.
    @MainActor
    static func run(_ action: Action, events: ShareCodeTemplateEvents, perform: () -> Void) {
        switch action {
        case .share: events.shareTapped()
        case .scan: events.scanTapped()
        }
        perform()
    }

    /// A reset people confirmed, from start to end, moving `isResetting` on and writing to `events`.
    ///
    /// While a reset runs, it does nothing and returns nil. Otherwise it writes the confirmation, then runs the app's
    /// `reset` in a task of its own, which it returns: started at once, and never cancelled by the screen, so a screen
    /// that goes while it runs doesn't cut it short. `isResetting` says it runs until it ends. A reset that threw is
    /// written with the error's type and case; one the app cancelled writes nothing.
    @MainActor
    @discardableResult
    static func reset(
        _ isResetting: Binding<Bool>,
        events: ShareCodeTemplateEvents,
        reset: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, Never>? {
        guard !isResetting.wrappedValue else { return nil }
        events.resetConfirmed()
        isResetting.wrappedValue = true
        return Task.immediate { @MainActor in
            do {
                try await reset()
            } catch is CancellationError {
                // The app stopped it: not a failure.
            } catch {
                events.resetFailed(error)
            }
            isResetting.wrappedValue = false
        }
    }
}

/// What a share-code screen writes to the log, under "ui.share-code-template", besides what every template writes:
/// each tap on share or scan, each reset people confirm, and each reset that failed. Never the code, the link or the
/// app's words.
struct ShareCodeTemplateEvents: TemplateEvents {
    /// The category a share-code screen writes under.
    static let category = "ui.share-code-template"

    let log: Log

    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People tapped the app's way to send the link.
    func shareTapped() {
        log.info("shareTapped")
    }

    /// People tapped the button that opens the app's scanner.
    func scanTapped() {
        log.info("scanTapped")
    }

    /// People confirmed a reset, which makes a new code and link.
    func resetConfirmed() {
        log.info("resetConfirmed")
    }

    /// The app's reset failed with `error`.
    func resetFailed(_ error: any Error) {
        log.error("resetFailed error=\(error)")
    }
}
