import NamusKitCore
import SwiftUI

/// The screen at the end of something people asked for, which says how it went: a payment, an order, a report, a
/// request or an account's deletion, done, failed or not settled yet.
///
/// The app passes the title and the ``OutcomeStatus`` it worked out; the template draws, in the middle of the screen,
/// a large symbol for the status, then the title, a detail under it, the facts on the theme's card surface, and the
/// app's bar pinned at the bottom. Each status has a symbol of its own shape and name as well as its tone: a check for
/// success, a cross for failure and a clock while pending, so none shows by colour alone. The template shows only the
/// status the app gives, so it never says a payment went through before the app knows. Each other part is a slot or
/// a value the app gives or leaves out:
///
/// - `detail`: what happens next, or why it failed and what to do about it, under the title.
/// - `facts`: what people may want to keep or check, such as a reference, an amount or a date, one row each.
/// - `bar`: what people do next, pinned at the bottom: usually an ``ActionBar``, such as "Done" and "View Order".
/// - `refresh`: what the template runs while the status is pending, after each `refreshInterval` on the view's
///   clock, so a payment the bank is still checking settles without people asking; it stops once the app's status
///   settles or the screen goes.
///
/// ```swift
/// OutcomeTemplate(
///     payment.title,          // the app's words for where it stands, such as "Payment received"
///     status: payment.status, // pending until the bank answers
///     detail: Text("We'll email your receipt.")
/// ) {
///     LabeledContent("Reference", value: payment.reference)
///     LabeledContent("Amount", value: payment.amount, format: .currency(code: "INR"))
/// } bar: {
///     ActionBar(primary: BarAction("Done") { dismiss() })
/// } refresh: {
///     await payment.reload()
/// }
/// ```
///
/// VoiceOver reads the template as a container: the status first, as an image named "Success", "Failed" or
/// "Pending", then the title, as a heading, the detail, each fact, and the bar. A status that changes while the screen
/// shows is announced in those words, and VoiceOver stays where it was. The template writes to the log under
/// "ui.outcome-template": at notice when it appears and goes, and the status as it's first shown and each time it
/// changes; and at debug each refresh, with the status after it. Never the title, the detail or the facts. The bar
/// writes its own taps, as an action bar does under "ui.action-bar".
///
/// Don't use it for a step of a task, which takes a ``StepFlowTemplate``, or for a short confirmation that needn't
/// take the screen, which takes a toast.
///
/// - Made of: the template frame, a centred scroll view of an ``IconTile`` of a named ``Icon``, the title and detail
///   in the theme's text roles, and the facts as grouped rows on the theme's card surface with a ``Separator``
///   between them.
/// - Used by: an app's payment, order, booking, report and request results.
public struct OutcomeTemplate<Facts: View, Bar: View>: View {
    private let title: Text
    private let status: OutcomeStatus
    private let detail: Text?
    private let refreshInterval: Duration
    private let facts: Facts
    private let bar: Bar
    private let refresh: (@MainActor () async -> Void)?

    /// How many refreshes have run while this screen showed, so each starts the next wait.
    @State private var refreshes = 0

    /// Creates an outcome titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        status: OutcomeStatus,
        detail: Text? = nil,
        refreshInterval: Duration = .seconds(5),
        @ViewBuilder facts: () -> Facts = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        refresh: (@MainActor () async -> Void)? = nil
    ) {
        self.init(
            Text(titleKey), status: status, detail: detail, refreshInterval: refreshInterval, facts: facts,
            bar: bar, refresh: refresh
        )
    }

    /// Creates an outcome titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        status: OutcomeStatus,
        detail: Text? = nil,
        refreshInterval: Duration = .seconds(5),
        @ViewBuilder facts: () -> Facts = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        refresh: (@MainActor () async -> Void)? = nil
    ) {
        self.init(
            Text(titleResource), status: status, detail: detail, refreshInterval: refreshInterval, facts: facts,
            bar: bar, refresh: refresh
        )
    }

    /// Creates an outcome titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        status: OutcomeStatus,
        detail: Text? = nil,
        refreshInterval: Duration = .seconds(5),
        @ViewBuilder facts: () -> Facts = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        refresh: (@MainActor () async -> Void)? = nil
    ) {
        self.init(
            Text(title), status: status, detail: detail, refreshInterval: refreshInterval, facts: facts,
            bar: bar, refresh: refresh
        )
    }

    /// Creates an outcome titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: How it went, in the app's words, such as "Payment received": the screen's heading.
    ///   - status: Where it stands, as the app worked it out; keep it pending until the app knows.
    ///   - detail: What happens next, or why it failed and what to do, under the title; none by default.
    ///   - refreshInterval: How long the template waits before each refresh while pending: 5 seconds by default.
    ///   - facts: What people may want to keep or check, one row each. None by default.
    ///   - bar: What people do next, pinned at the bottom, which draws its own surface, as an ``ActionBar`` does. None
    ///     by default.
    ///   - refresh: What the template runs after each wait while the status is pending; nil for none.
    public init(
        _ title: Text,
        status: OutcomeStatus,
        detail: Text? = nil,
        refreshInterval: Duration = .seconds(5),
        @ViewBuilder facts: () -> Facts = { EmptyView() },
        @ViewBuilder bar: () -> Bar = { EmptyView() },
        refresh: (@MainActor () async -> Void)? = nil
    ) {
        self.title = title
        self.status = status
        self.detail = detail
        self.refreshInterval = refreshInterval
        self.facts = facts()
        self.bar = bar()
        self.refresh = refresh
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.viewClock) private var clock
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The outcome.
    public var body: some View {
        let events = OutcomeTemplateEvents(log: log)
        TemplateFrame(
            OutcomeTemplateEvents.self,
            phase: .loaded,
            refresh: nil,
            hasSideColumn: false
        ) { arrangement in
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                OutcomeTemplateContent(title: title, status: status, detail: detail, facts: facts)
                    .padding(.vertical, theme.spacing.xLarge)
            }
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            EmptyView()
        } bottom: {
            bar
        }
        .onChange(of: status, initial: true) { previous, status in
            OutcomeTemplateLook.shown(status, previous: previous, events: events) {
                OutcomeTemplateLook.announce(status, in: locale, through: announcer)
            }
        }
        .onChange(of: refreshes) {
            events.refreshed(status)
        }
        .task(id: OutcomeTemplateLook.Wait(status: status, refreshes: refreshes)) {
            guard let refresh, OutcomeTemplateLook.refreshes(status, hasRefresh: true) else { return }
            let stopwatch = clock.stopwatch()
            if await OutcomeTemplateLook.refresh(after: refreshInterval, stopwatch: stopwatch, refresh: refresh) {
                refreshes += 1
            }
        }
    }
}

/// The outcome's content, centred one part under another: the status's symbol, the title as a heading, the detail,
/// then the facts.
private struct OutcomeTemplateContent<Facts: View>: View {
    let title: Text
    let status: OutcomeStatus
    let detail: Text?
    let facts: Facts

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let symbol = OutcomeTemplateLook.symbol(for: status)
        VStack(spacing: theme.spacing.large) {
            IconTile(
                Icon(OutcomeTemplateLook.statusWords(status), systemImage: symbol.glyph, textStyle: .largeTitle),
                fill: symbol.tone,
                in: .circle
            )
            VStack(spacing: theme.spacing.small) {
                title
                    .textRole(.title)
                    .viewAccessibility(OutcomeTemplateLook.title)
                if let detail {
                    detail
                        .textRole(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            TemplateGroupedRows(content: facts)
        }
    }
}

/// An outcome's rules: each status's symbol and words, when it refreshes and how long it waits, and what a change of
/// status does. Pure value code, but for the events and the announcer it's handed.
enum OutcomeTemplateLook {
    /// A status's symbol: its SF Symbol, whose shape tells the statuses apart, and the tone it's filled with.
    struct Symbol: Hashable {
        /// The SF Symbol drawn on the tile.
        let glyph: String
        /// The tone the tile is filled with.
        let tone: Tone
    }

    /// What a refresh's wait starts again for: each status the app gives, and each refresh that has run.
    struct Wait: Hashable {
        let status: OutcomeStatus
        let refreshes: Int
    }

    /// The title: a heading, the first on the screen.
    static let title = ViewAccessibility(traits: .isHeader)

    /// The symbol for `status`: a check in the success tone, a cross in the danger tone, or a clock in the warning
    /// tone.
    static func symbol(for status: OutcomeStatus) -> Symbol {
        switch status {
        case .success: Symbol(glyph: "checkmark", tone: .success)
        case .failure: Symbol(glyph: "xmark", tone: .danger)
        case .pending: Symbol(glyph: "clock", tone: .warning)
        }
    }

    /// The symbol's name for `status`, which VoiceOver reads and a change of status announces: "Success", "Failed" or
    /// "Pending".
    static func statusWords(_ status: OutcomeStatus) -> LocalizedStringResource {
        switch status {
        case .success:
            LocalizedStringResource(
                "outcome-template.success",
                defaultValue: "Success",
                bundle: #bundle,
                comment: """
                    The name of the check at the top of a screen saying something people asked for, such as a \
                    payment, went through.
                    """
            )
        case .failure:
            LocalizedStringResource(
                "outcome-template.failure",
                defaultValue: "Failed",
                bundle: #bundle,
                comment: """
                    The name of the cross at the top of a screen saying something people asked for, such as a \
                    payment, didn't go through.
                    """
            )
        case .pending:
            LocalizedStringResource(
                "outcome-template.pending",
                defaultValue: "Pending",
                bundle: #bundle,
                comment: """
                    The name of the clock at the top of a screen saying something people asked for isn't settled \
                    yet, such as a payment the bank is still checking.
                    """
            )
        }
    }

    /// Whether an outcome in `status` refreshes: only while pending, and only where the app gave a refresh.
    static func refreshes(_ status: OutcomeStatus, hasRefresh: Bool) -> Bool {
        status == .pending && hasRefresh
    }

    /// Waits `interval` on `stopwatch`, then runs `refresh`: true once it has run, false where the wait was
    /// cancelled, as it is when the status settles or the screen goes first.
    @MainActor
    static func refresh(
        after interval: Duration,
        stopwatch: Stopwatch,
        refresh: @MainActor () async -> Void
    ) async -> Bool {
        do {
            try await stopwatch.sleep(for: interval)
        } catch {
            return false
        }
        guard !Task.isCancelled else { return false }
        await refresh()
        return true
    }

    /// What `status`, shown after `previous`, does: it's written to `events` as it's first shown and each time it
    /// changes, and announced through `announce` only when it changes, since the first is read where the screen is.
    @MainActor
    static func shown(
        _ status: OutcomeStatus,
        previous: OutcomeStatus,
        events: OutcomeTemplateEvents,
        announce: () -> Void
    ) {
        events.outcome(status)
        if status != previous {
            announce()
        }
    }

    /// Has VoiceOver say `status`'s words, in `locale`, through `announcer`, staying where it was.
    @MainActor
    static func announce(_ status: OutcomeStatus, in locale: Locale, through announcer: Announcer) {
        announcer.announce(SpokenTitle.resource(statusWords(status)).resolved(in: locale))
    }
}

/// What an outcome template writes to the log, under "ui.outcome-template": the entries every template writes, the
/// status as it's first shown and as it changes, and each refresh with the status after it.
struct OutcomeTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.outcome-template"

    let log: Log

    /// Events written to `log`, under the outcome template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The outcome showed `status`, as it was first drawn or as it changed.
    func outcome(_ status: OutcomeStatus) {
        log.notice("outcome status=\(name: status)")
    }

    /// A refresh ran while pending, and the outcome is now `status`.
    func refreshed(_ status: OutcomeStatus) {
        log.debug("refreshed status=\(name: status)")
    }
}
