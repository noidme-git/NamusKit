import NamusKitCore
import SwiftUI

/// The checks a person can pass, each in a row with where it stands: verified, in review, not verified yet, or failed,
/// with a way to start the check or try it again.
///
/// The app passes each check: its name in the app's words, such as "Phone number", its ``VerificationKind``, which
/// gives the row its symbol, where it stands, and a line about it, such as what failed and what to do next. The kit
/// says where each one stands in its own words, "Verified", "In review", "Not verified" or "Couldn't verify", and
/// offers Verify on a check not started and Try Again on one that failed. Each kind appears once: a row is known by its
/// kind, so it keeps its place when its status changes. The app runs the check itself; the list only shows it.
///
/// ```swift
/// VerificationList([
///     .init(Text("Photo"), kind: .photo, status: .verified),
///     .init(Text("Government ID"), kind: .identity, status: .pending, detail: Text("Usually a day")),
///     .init(Text("Phone number"), kind: .phone, status: .notStarted)
/// ]) { kind in
///     startVerification(of: kind)
/// }
/// ```
///
/// - States: each row verified, with the kind's symbol in the accent; in review; not verified, offering Verify; or
///   failed, in danger's words, offering Try Again. A row with or without the app's line.
/// - Interactions: a tap on a row that offers Verify or Try Again runs `onVerify` with its kind; the other rows don't
///   act.
///
/// VoiceOver reads each row as one element: the check's name, the app's line, where it stands, then the action it
/// offers, as a button where it acts, which activating starts as a tap does; Voice Control answers to the check's name
/// and to the action's words. The rows sit together on the card surface, each inset by the theme's spacing, at least
/// the theme's row height, so a screen places the list as it is. At accessibility text sizes where it stands goes
/// under the name, and every part starts at the leading edge, so the rows mirror in right-to-left languages.
///
/// It writes to the log under "ui.verification-list": at debug, how many checks are verified out of how many as it
/// appears and as that changes; at info, a tap to verify, with the kind's name for the kit's own kinds and only
/// "custom" and the redacted identifier for the app's. Never the app's words.
///
/// Don't use it to show that someone else is verified: that's a ``VerificationBadge`` beside their name.
///
/// - Made of: a ``ListRow`` for each check, with the kind's symbol as its ``VerificationBadge`` shows it in an
///   ``Icon``, where it stands in the ``CaptionLabelStyle``, and a ``Separator`` between rows, on the card
///   `surface(_:)`; a `Button` around each row that acts.
/// - Used by: an app's account, safety and profile settings.
public struct VerificationList: View {
    /// One check in the list: its name in the app's words, its kind, where it stands, and a line about it.
    public struct Item: Sendable, Equatable, Identifiable {
        /// The check's name, such as "Phone number".
        public var title: Text
        /// What the check is about, which gives the row its symbol. A list has one item of each kind.
        public var kind: VerificationKind
        /// Where the check stands.
        public var status: Status
        /// A line about the check from the app, such as when it was done or why it failed; nil for none.
        public var detail: Text?

        /// The item's identifier: its kind's.
        public var id: String {
            kind.id
        }

        /// Creates one check.
        ///
        /// - Parameters:
        ///   - title: The check's name, in the app's words.
        ///   - kind: What the check is about, which gives the row its symbol.
        ///   - status: Where the check stands.
        ///   - detail: A line about the check, such as why it failed and what to do next; nil, the default, for none.
        public init(_ title: Text, kind: VerificationKind, status: Status, detail: Text? = nil) {
            self.title = title
            self.kind = kind
            self.status = status
            self.detail = detail
        }
    }

    /// Where a check stands.
    public enum Status: Sendable, Hashable, CaseIterable {
        /// The check passed.
        case verified
        /// The check was started and is waiting on the app or a reviewer.
        case pending
        /// The person hasn't started the check: the row offers Verify.
        case notStarted
        /// The check didn't pass: the row offers Try Again.
        case failed
    }

    private let items: [Item]
    private let onVerify: (VerificationKind) -> Void

    /// Creates the list.
    ///
    /// - Parameters:
    ///   - items: The checks, in the order they're shown, one of each kind.
    ///   - onVerify: What a tap on Verify or Try Again does, given the check's kind, such as starting the check.
    public init(_ items: [Item], onVerify: @escaping (VerificationKind) -> Void) {
        self.items = items
        self.onVerify = onVerify
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The list.
    public var body: some View {
        let events = VerificationListEvents(log: log)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Separator()
                }
                row(item, events: events)
            }
        }
        .surface(.card)
        .logsShowing(VerificationListLook.counts(items), as: VerificationListEvents.self)
    }

    /// A check's row: a button where it offers an action, its content alone where it doesn't.
    @ViewBuilder
    private func row(_ item: Item, events: VerificationListEvents) -> some View {
        if let action = VerificationListLook.actionWords(item.status) {
            let verify = { VerificationListLook.verify(item.kind, events: events, onVerify: onVerify) }
            let accessibility = VerificationListLook.actionAccessibility(title: item.title, action: action)
            Button(action: verify) {
                content(item, action: action)
                    .contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(accessibility) { (_: VerificationListLook.Action) in
                verify()
            }
        } else {
            content(item, action: nil)
        }
    }

    /// The kind's symbol, the check's name and the app's line, then where it stands and the action it offers, inset
    /// from the card's edges, so a symbol's badge never reaches past them.
    private func content(_ item: Item, action: LocalizedStringResource?) -> some View {
        ListRow(item.title, subtitle: item.detail) {
            Icon(systemImage: item.kind.badgeSymbol, coloring: VerificationListLook.symbolColoring(item.status))
        } trailing: {
            VStack(alignment: theme.stacksContent ? .leading : .trailing, spacing: theme.spacing.xxSmall) {
                Label {
                    Text(VerificationListLook.statusWords(item.status))
                } icon: {
                    Image(systemName: VerificationListLook.statusSymbol(item.status))
                }
                .labelStyle(CaptionLabelStyle(tone: VerificationListLook.statusTone(item.status)))
                .viewAccessibility(VerificationListLook.statusAccessibility(item.status))
                if let action {
                    Text(action)
                        .textLook(VerificationListLook.actionLook)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, theme.spacing.medium)
        .padding(.vertical, theme.spacing.xSmall)
    }
}

#Preview("Verification list") {
    ThemesPreview {
        VerificationList([
            .init(Text(verbatim: "Photo"), kind: .photo, status: .verified),
            .init(
                Text(verbatim: "Government ID"),
                kind: .identity,
                status: .pending,
                detail: Text(verbatim: "Usually a day")
            ),
            .init(Text(verbatim: "Phone number"), kind: .phone, status: .notStarted),
            .init(
                Text(verbatim: "Email"),
                kind: .email,
                status: .failed,
                detail: Text(verbatim: "The link expired. Send a new one.")
            )
        ]) { _ in }
        .frame(width: 360)
    }
}
