import NamusKitCore
import SwiftUI

extension View {
    /// Disables this control for `reason`, which shows under it and which VoiceOver reads as its hint; nil leaves the
    /// control as the views around it say.
    ///
    /// A control people can't use now says why, in the app's words, such as "Return window closed on 2 Dec", rather
    /// than leaving them to guess at a dimmed button. Giving a reason disables the control, as `disabled(true)` does,
    /// so a reason never shows beside a control that still works; pass nil once it can be used again.
    ///
    /// ```swift
    /// Button("Return items") { startReturn() }
    ///     .buttonStyle(.secondary)
    ///     .disabledReason(order.canReturn ? nil : Text("Return window closed on 2 Dec"))
    /// ```
    ///
    /// The reason sits under the control, from its leading edge, in the secondary text role, which keeps its contrast
    /// while the control dims, and wraps onto as many lines as it needs at every text size. VoiceOver reads the
    /// control as dimmed, then the reason as its hint; the words drawn under it are skipped, so they're heard once.
    /// It mirrors in right-to-left languages.
    ///
    /// It writes to the log under "ui.disabled-reason", at debug, each time a reason shows. Never its words.
    ///
    /// Don't use it to explain a control that works, or for a long explanation: that's a note beside the control, such
    /// as a ``Banner``.
    ///
    /// - Made of: SwiftUI's `disabled(_:)`, the reason in the secondary text role, and the hint VoiceOver reads.
    /// - Used by: an app's buttons, in the kit's styles or its own. An ``ActionBar`` says why each of its actions can't
    ///   be taken the same way, with every reason under the bar, and a ``SearchField`` why each of its accessories
    ///   can't, with every reason under the field.
    public func disabledReason(_ reason: Text?) -> some View {
        modifier(DisabledReasonModifier(reason: reason))
    }
}

/// A control disabled for a reason: the control, disabled and hinted with the reason, and the reason under it.
private struct DisabledReasonModifier: ViewModifier {
    let reason: Text?

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: DisabledReasonLook.spacing(in: theme)) {
            content
                .disabled(reason != nil)
                .viewAccessibility(DisabledReasonLook.accessibility(reason))
            if let reason {
                DisabledReasonText(reason)
            }
        }
        .onAppear {
            if reason != nil {
                DisabledReasonEvents(log: log).shown()
            }
        }
        .onChange(of: reason != nil) { _, hasReason in
            if hasReason {
                DisabledReasonEvents(log: log).shown()
            }
        }
    }
}

/// Why a control can't be used now, as the kit writes it under the control or the bar that holds it: in the secondary
/// text role, from the leading edge, wrapping onto as many lines as it needs, with room for the marks scripts such as
/// Tamil draw past a line. VoiceOver skips it, as it reads the words as the control's hint.
struct DisabledReasonText: View {
    private let reason: Text

    /// The words of `reason`.
    init(_ reason: Text) {
        self.reason = reason
    }

    var body: some View {
        reason
            .textRole(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .textMarkRoom()
            .viewAccessibility(.hidden)
    }
}

/// Why each of several controls can't be used now, as one list under the row that holds them, such as a bar's actions
/// or a search field's buttons: each reason as ``SwiftUI/View/disabledReason(_:)`` writes one, from the leading edge,
/// in the order VoiceOver reads the controls. VoiceOver hears each as its control's hint, so the words drawn here are
/// skipped. The one owner of how such reasons stack; what holds the list says when they're written.
struct DisabledReasonList<ID: Hashable>: View {
    private let reasons: [DisabledReason<ID>]

    @Environment(\.resolvedTheme) private var theme

    /// The list of `reasons`, in the order their controls are read.
    init(_ reasons: [DisabledReason<ID>]) {
        self.reasons = reasons
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DisabledReasonLook.spacing(in: theme)) {
            ForEach(reasons) { reason in
                DisabledReasonText(reason.words)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Why one of several controls can't be used now, and what tells that control apart from the others, such as its
/// place in a bar or its symbol.
struct DisabledReason<ID: Hashable>: Identifiable {
    /// The control's identity among the others.
    let id: ID
    /// The app's words.
    let words: Text
}

/// How a reason a control can't be used is laid out and heard: pure value code, which writes nothing to the log.
enum DisabledReasonLook {
    /// The space between a control, or the row of a bar's controls, and the reason under it.
    static func spacing(in theme: ResolvedTheme) -> CGFloat {
        theme.spacing.xxSmall
    }

    /// What VoiceOver hears of a control besides its own words: `reason` as its hint, after its name and "dimmed";
    /// nothing more where there's no reason.
    static func accessibility(_ reason: Text?) -> ViewAccessibility {
        ViewAccessibility(hint: reason.map(ViewAccessibility.Words.given))
    }
}

/// What a control disabled for a reason writes to the log, under "ui.disabled-reason": each time a reason shows. Never
/// its words.
struct DisabledReasonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.disabled-reason"

    /// Events written to `log`, under the disabled reason's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A reason shows under a control, as it appears with one or as one is given.
    func shown() {
        log.debug("shown")
    }
}

#Preview("Disabled reason") {
    ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            Button(String("Return items")) {}
                .buttonStyle(.secondary)
                .disabledReason(Text(verbatim: "Return window closed on 2 Dec"))
            Button(String("Add more items")) {}
                .buttonStyle(.primary)
                .disabledReason(nil)
        }
        .frame(width: 300)
    }
}
