import NamusKitCore
import SwiftUI

/// A code two people compare in person, to know their conversation is with each other and no one in between: a
/// safety number, or a code that pairs a new device. It shows the code as a QR code to scan and in groups of
/// characters to read out, with what people do once they've compared it.
///
/// ```swift
/// SecurityCodeCard(
///     code: safetyNumber.digits,
///     payload: safetyNumber.scannable,
///     status: contact.isVerified ? .verified : .unverified
/// ) {
///     showScanner()
/// } onMarkVerified: {
///     contact.markVerified()
/// }
/// ```
///
/// The QR code fills the card's width; under it, the code in groups, then the actions: Scan code, where the app can
/// scan, Copy, which puts the written code on this device's pasteboard for two minutes, and Mark as verified. Once
/// verified, the card shows the identity-verified mark in place of Mark as verified. When the code has changed since
/// it was verified, as it does when the other person reinstalls or someone steps in between, a warning in words with a
/// warning symbol comes first, and Mark as verified comes back. The QR code's own Copy action is off: the written code
/// is the one people copy.
///
/// - States: ``Status/unverified``, ``Status/verified`` and ``Status/changed``, the warning.
/// - Interactions: Scan code runs `onScan`; Copy copies the written code; Mark as verified runs `onMarkVerified`.
///
/// VoiceOver reads the card as a group: the warning when there is one, the QR code by its name, "Security code", the
/// code one group at a time with each character spelled out, the verified mark, then each action as a button. It
/// announces "Copied" after a copy, and "Marked as verified" when the code becomes verified while it shows. Each button
/// shows the theme's focus ring, takes taps over at least ``HitArea/minimumSize`` and answers to its words with Voice
/// Control. It writes to the log under "ui.security-code-card": at info, a tap on Scan code, a copy and a tap on Mark
/// as verified; at warning, the changed code as it shows. Never the code or what the QR code holds.
///
/// Don't use it for a code people type in: that's a ``CodeField``. Don't show it where others can see it, and don't
/// put a secret in it: a safety number is meant to be compared aloud.
///
/// - Made of: a ``QRCodeImage``, a ``CodeGroupsText``, a ``VerificationBadge``, an ``Icon`` and words in text roles
///   for the warning, and buttons in the kit's styles, on the card surface, from ``SecurityCodeCardTokens``. It's an
///   organism, not the molecule the catalogue first listed, because the QR code is a molecule itself.
/// - Used by: an app's contact verification and device pairing screens.
public struct SecurityCodeCard: View {
    /// Whether the person has compared the code, and whether it has changed since.
    public enum Status: Sendable, Hashable, CaseIterable {
        /// Not yet compared.
        case unverified
        /// Compared and marked as verified.
        case verified
        /// Marked as verified once, but the code has changed since: compare it again.
        case changed
    }

    private let code: String
    private let payload: String
    private let status: Status
    private let onScan: (() -> Void)?
    private let onMarkVerified: () -> Void

    /// Creates a security code card.
    ///
    /// - Parameters:
    ///   - code: The code, as people read it out, such as a safety number's digits.
    ///   - payload: What the QR code holds, for the other person's camera.
    ///   - status: Whether the person has compared the code; not yet by default.
    ///   - onScan: What Scan code does, such as opening the app's scanner; nil, the default, shows no Scan code.
    ///   - onMarkVerified: What Mark as verified does.
    public init(
        code: String,
        payload: String,
        status: Status = .unverified,
        onScan: (() -> Void)? = nil,
        onMarkVerified: @escaping () -> Void
    ) {
        self.code = code
        self.payload = payload
        self.status = status
        self.onScan = onScan
        self.onMarkVerified = onMarkVerified
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.pasteboard) private var pasteboard
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let tokens = theme.components.securityCodeCard
        let events = SecurityCodeCardEvents(log: log)
        VStack(spacing: tokens.spacing(in: theme)) {
            if status == .changed {
                SecurityCodeCardWarning()
            }
            QRCodeImage(payload, label: Text(SecurityCodeCardLook.codeName))
                .qrCodeCopyable(false)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity)
            CodeGroupsText(code, groupLength: tokens.resolvedGroupLength)
            if status == .verified {
                VerificationBadge(.identity, showsCaption: true)
            }
            actions(events: events)
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity)
        .surface(.card)
        .viewAccessibility(SecurityCodeCardLook.accessibility)
        .logsShowing(status, as: SecurityCodeCardEvents.self)
        .onChange(of: status) { _, status in
            SecurityCodeCardLook.statusChanged(to: status, locale: locale, announcer: announcer)
        }
    }

    /// Scan code and Copy side by side, or one under the other at the accessibility sizes, then Mark as verified
    /// until the code is verified.
    private func actions(events: SecurityCodeCardEvents) -> some View {
        let layout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.small)
        return VStack(spacing: theme.spacing.small) {
            layout {
                if let onScan {
                    Button {
                        SecurityCodeCardLook.scan(events: events, onScan: onScan)
                    } label: {
                        Text(SecurityCodeCardLook.scanName)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.secondary)
                }
                Button {
                    SecurityCodeCardLook.copy(
                        code,
                        to: pasteboard,
                        events: events,
                        announcer: announcer,
                        locale: locale
                    )
                } label: {
                    Text(KitWords.copy)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
            }
            if status != .verified {
                Button {
                    SecurityCodeCardLook.markVerified(events: events, onMarkVerified: onMarkVerified)
                } label: {
                    Text(SecurityCodeCardLook.markName)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.primary)
            }
        }
    }
}

/// The warning a changed code shows first: a warning symbol and the kit's words.
private struct SecurityCodeCardWarning: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Icon(systemImage: SecurityCodeCardLook.changedSymbol, coloring: .warning)
                .viewAccessibility(.hidden)
            Text(SecurityCodeCardLook.changedWords)
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom(.vertical)
    }
}

/// What a security code card shows, what VoiceOver hears of it, and what its buttons do: pure value code, which writes
/// only what its caller passes it.
enum SecurityCodeCardLook {
    /// What VoiceOver hears of the card: a group whose parts keep their own words.
    static let accessibility = ViewAccessibility(element: .container)
    /// The symbol before a changed code's warning.
    static let changedSymbol = "exclamationmark.triangle.fill"

    /// What Scan code does: writes it, then runs `onScan`.
    static func scan(events: SecurityCodeCardEvents, onScan: () -> Void) {
        events.scanTapped()
        onScan()
    }

    /// What Mark as verified does: writes it, then runs `onMarkVerified`.
    static func markVerified(events: SecurityCodeCardEvents, onMarkVerified: () -> Void) {
        events.markedVerified()
        onMarkVerified()
    }

    /// What Copy does: puts the written code on `pasteboard`, writes that it did, never the code, and announces
    /// "Copied" in `locale` through `announcer`.
    @MainActor
    static func copy(
        _ code: String,
        to pasteboard: Pasteboard,
        events: SecurityCodeCardEvents,
        announcer: Announcer,
        locale: Locale
    ) {
        pasteboard.copy(code)
        events.copied()
        announcer.announce(SpokenTitle.resource(CopyableTextLook.copiedWords).resolved(in: locale))
    }

    /// The code's status changed while the card showed: "Marked as verified" announced, in `locale`, as it becomes
    /// verified. A changed code's warning is read where it shows, first in the card.
    @MainActor
    static func statusChanged(to status: SecurityCodeCard.Status, locale: Locale, announcer: Announcer) {
        guard status == .verified else { return }
        announcer.announce(SpokenTitle.resource(markedVerified).resolved(in: locale))
    }

    /// "Security code": what VoiceOver calls the card's QR code.
    static var codeName: LocalizedStringResource {
        LocalizedStringResource(
            "Security code",
            bundle: #bundle,
            comment: """
                What VoiceOver calls a QR code two people scan or compare in person, to check that their \
                conversation is with each other and no one in between.
                """
        )
    }

    /// "Scan code": the button that opens the app's scanner.
    static var scanName: LocalizedStringResource {
        LocalizedStringResource(
            "Scan code",
            bundle: #bundle,
            comment: "The button under a security code that opens the camera to scan the other person's code."
        )
    }

    /// "Mark as verified": the button people tap once they've compared the code.
    static var markName: LocalizedStringResource {
        LocalizedStringResource(
            "Mark as verified",
            bundle: #bundle,
            comment: """
                The button under a security code that people tap once they've compared it with the other person's \
                and it matched.
                """
        )
    }

    /// "Marked as verified": what VoiceOver announces as the code becomes verified.
    static var markedVerified: LocalizedStringResource {
        LocalizedStringResource(
            "Marked as verified",
            bundle: #bundle,
            comment: "What VoiceOver announces once a security code two people compared is marked as verified."
        )
    }

    /// The warning a changed code shows.
    static var changedWords: LocalizedStringResource {
        LocalizedStringResource(
            "This code has changed since you verified it. Compare it again.",
            bundle: #bundle,
            comment: """
                A warning over a security code people had compared and marked as verified: the code is now a \
                different one, as it is when the other person reinstalls the app, so they should compare it again.
                """
        )
    }
}

/// What a security code card writes to the log, under "ui.security-code-card": taps on Scan code, copies, taps on Mark
/// as verified, and a changed code as it shows. Never the code or what the QR code holds.
struct SecurityCodeCardEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.security-code-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card appeared, with the code's `status`: a warning where it has changed.
    func appeared(_ status: SecurityCodeCard.Status) {
        if status == .changed {
            log.warning("changedShown")
        }
    }

    /// The code's status changed to `status`: a warning where it has changed.
    func changed(_ status: SecurityCodeCard.Status) {
        if status == .changed {
            log.warning("changedShown")
        }
    }

    /// The card went: nothing to write.
    func disappeared() {}

    /// A person tapped Scan code.
    func scanTapped() {
        log.info("scanTapped")
    }

    /// A person copied the code.
    func copied() {
        log.info("copied")
    }

    /// A person tapped Mark as verified.
    func markedVerified() {
        log.info("markedVerified")
    }
}

#Preview("Security code card") {
    ThemesPreview {
        SecurityCodeCard(
            code: "37281 04815 99210 66473 12058 74391",
            payload: "sample-pairing-payload",
            status: .changed
        ) {} onMarkVerified: {}
        .frame(width: 320)
        SecurityCodeCard(
            code: "37281 04815 99210 66473 12058 74391",
            payload: "sample-pairing-payload",
            status: .verified
        ) {}
        .frame(width: 320)
    }
}
