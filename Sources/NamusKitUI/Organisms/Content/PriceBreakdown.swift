import NamusKitCore
import SwiftUI

/// What an order costs, line by line, then its total: the subtotal, each fee, tax and discount the app passes, and
/// what the person saves.
///
/// Every line comes from the app, in its order and its words, and the kit adds none: a fee the app passes is always
/// a line, and the breakdown has no line of its own but the total, so no cost is left out or slipped in. The lines show
/// under "Price details" at first, so each fee is seen before the order is placed; a person may hide them, leaving the
/// total, and show them again. A line whose amount isn't known yet says so in the app's words, such as "Calculated at
/// the next step". The total is the app's, emphasized, in the person's locale, and the savings, where the app gives
/// them, show under it in the tokens' tone: "You save ₹200".
///
/// ```swift
/// PriceBreakdown(
///     lines: [
///         Fact(id: "items", label: Text("Items (3)"), value: .shown(Text(subtotal, format: .currency(code: "INR")))),
///         Fact(id: "delivery", label: Text("Delivery"), value: .shown(Text("Free"))),
///         Fact(id: "packing", label: Text("Packing"), value: .shown(Text(packing, format: .currency(code: "INR")))),
///         Fact(id: "discount", label: Text("Discount"),
///              value: .shown(Text(-discount, format: .currency(code: "INR"))))
///     ],
///     total: Price(amount: 1_240, currencyCode: "INR"),
///     savings: Price(amount: 200, currencyCode: "INR")
/// )
/// ```
///
/// - States: the lines shown or hidden; a line not known yet, in the app's words; with or without savings.
/// - Interactions: "Price details" hides or shows the lines.
///
/// VoiceOver reads "Price details" as a button whose hint says what activating it does, then each line as one element,
/// label then value, then the total and the savings in words, "Total, 1,240 Indian rupees". The rows wrap rather than
/// being cut short, and at the accessibility text sizes each value goes under its label. Its padding, row spacing and
/// savings' tone come from ``PriceBreakdownTokens``.
///
/// It writes to the log under "ui.price-breakdown": at debug how many lines it shows, as it shows, changes and goes,
/// and at info a person hiding or showing the details. Never a label or an amount.
///
/// Don't use it to work prices out: the app adds up its own lines and total. Don't use it for facts that aren't money:
/// that's a ``FactList``.
///
/// - Made of: a button with the details' title in a text role and an ``Icon``, a ``FactRow`` for each line and for the
///   total, a ``Separator`` above the total, and the savings in a text look, on the card `surface(_:)`.
/// - Used by: an app's cart, checkout and order details.
public struct PriceBreakdown: View {
    private let lines: [Fact]
    private let total: Price
    private let savings: Price?

    /// Creates a breakdown of an order's price.
    ///
    /// - Parameters:
    ///   - lines: Every line of the price, in order: the subtotal, each fee, tax and discount, as the app works them
    ///     out and words them.
    ///   - total: What the order costs in all.
    ///   - savings: What the person saves on it; none by default.
    public init(lines: [Fact], total: Price, savings: Price? = nil) {
        self.lines = lines
        self.total = total
        self.savings = savings
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isExpanded = true

    /// The breakdown.
    public var body: some View {
        let tokens = theme.components.priceBreakdown
        let metrics = PriceBreakdownMetrics(tokens, in: theme)
        VStack(alignment: .leading, spacing: metrics.rowSpacing) {
            Button {
                PriceBreakdownLook.toggleDetails(
                    $isExpanded,
                    motion: theme.motion,
                    events: PriceBreakdownEvents(log: log)
                )
            } label: {
                HStack(spacing: theme.spacing.xSmall) {
                    Text(PriceBreakdownLook.detailsWords)
                        .textRole(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Icon(systemImage: PriceBreakdownLook.symbol(isExpanded: isExpanded), textStyle: .body)
                }
                .textMarkRoom()
                .contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(PriceBreakdownLook.detailsAccessibility(isExpanded: isExpanded))
            if isExpanded {
                ForEach(lines) { line in
                    FactRow(line)
                }
            }
            Separator()
            FactRow(
                id: "total",
                label: Text(PriceBreakdownLook.totalWords),
                price: total,
                zero: .amount,
                isEmphasized: true
            )
            if let savings {
                Text(PriceBreakdownLook.savingsWords(savings, style: PriceFormat.shownStyle(for: savings)))
                    .textLook(TextLook(.secondary, coloring: .tone(tokens.resolvedSavingsTone)))
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom()
                    .viewAccessibility(PriceBreakdownLook.savingsAccessibility(savings))
            }
        }
        .padding(metrics.padding)
        .surface(.card)
        .logsShowing(lines.count, as: PriceBreakdownEvents.self)
    }
}

/// What a price breakdown says, what VoiceOver hears of it, and what its details button does.
enum PriceBreakdownLook {
    /// "Price details": the button that hides or shows the lines.
    static var detailsWords: LocalizedStringResource {
        LocalizedStringResource(
            "Price details",
            bundle: #bundle,
            comment: "The button above an order's price lines, such as its fees and taxes, that hides or shows them."
        )
    }

    /// "Total": the label of what an order costs in all.
    static var totalWords: LocalizedStringResource {
        LocalizedStringResource(
            "Total",
            bundle: #bundle,
            comment: """
                The label of what an order costs in all, under the lines of its price; or of what a plan to pay in \
                installments costs in all, interest included.
                """
        )
    }

    /// The chevron beside "Price details": up while the lines show, which hides them, else down.
    static func symbol(isExpanded: Bool) -> String {
        isExpanded ? "chevron.up" : "chevron.down"
    }

    /// "You save ₹200": what the person saves, its amount written in `style`.
    static func savingsWords(_ savings: Price, style: Decimal.FormatStyle.Currency) -> LocalizedStringResource {
        LocalizedStringResource(
            "You save \(PriceFormat.shownAmount(of: savings), format: style)",
            bundle: #bundle,
            comment: "Under an order's total, what the person saves on it: You save ₹200."
        )
    }

    /// What VoiceOver hears of the savings: "You save 200 Indian rupees", the amount in words.
    static func savingsAccessibility(_ savings: Price) -> ViewAccessibility {
        ViewAccessibility(label: .words(.kit(savingsWords(savings, style: PriceFormat.spokenStyle(for: savings)))))
    }

    /// What VoiceOver hears of the details button: its name, as drawn, and a hint that says what activating it does.
    static func detailsAccessibility(isExpanded: Bool) -> ViewAccessibility {
        ViewAccessibility(
            hint: .kit(
                isExpanded
                    ? LocalizedStringResource(
                        "Hides the price details",
                        bundle: #bundle,
                        comment: "VoiceOver's hint for the button above an order's price lines while they show."
                    )
                    : LocalizedStringResource(
                        "Shows the price details",
                        bundle: #bundle,
                        comment: "VoiceOver's hint for the button above an order's price lines while they're hidden."
                    )
            ),
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What the details button does: writes whether the lines will show, then hides or shows them in the standard
    /// motion of `motion`.
    static func toggleDetails(_ isExpanded: Binding<Bool>, motion: Theme.MotionStyle, events: PriceBreakdownEvents) {
        events.detailsToggled(isExpanded: !isExpanded.wrappedValue)
        withAnimation(motion.animation(.standard)) {
            isExpanded.wrappedValue.toggle()
        }
    }
}

/// A price breakdown's spacing where it's drawn: its tokens over the theme's.
struct PriceBreakdownMetrics: Hashable {
    /// The space around the rows, inside the card.
    let padding: CGFloat
    /// The space between rows.
    let rowSpacing: CGFloat

    /// The metrics of a price breakdown with `tokens` in `theme`.
    init(_ tokens: PriceBreakdownTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        rowSpacing = TokenSafety.spacing(tokens.rowSpacing, in: theme, standard: theme.spacing.small)
    }
}

/// What a price breakdown writes to the log, under "ui.price-breakdown": how many lines it shows, as it shows, changes
/// and goes, and a person hiding or showing them. Never a label or an amount.
struct PriceBreakdownEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.price-breakdown"

    /// Events written to `log`, under the price breakdown's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The breakdown appeared, with `lines` lines.
    func appeared(_ lines: Int) {
        log.debug("shown lines=\(lines)")
    }

    /// The app changed the breakdown to `lines` lines while it showed.
    func changed(_ lines: Int) {
        log.debug("changed lines=\(lines)")
    }

    /// The breakdown went.
    func disappeared() {
        log.debug("disappeared")
    }

    /// A person hid the lines, or showed them where `isExpanded`.
    func detailsToggled(isExpanded: Bool) {
        log.info("detailsToggled isExpanded=\(isExpanded)")
    }
}

#Preview("Price breakdown") {
    let lines = [
        Fact(id: "items", label: Text(verbatim: "Items (3)"), value: .shown(Text(verbatim: "₹1,400"))),
        Fact(id: "delivery", label: Text(verbatim: "Delivery"), value: .shown(Text(verbatim: "Free"))),
        Fact(id: "packing", label: Text(verbatim: "Packing fee"), value: .shown(Text(verbatim: "₹40"))),
        Fact(id: "discount", label: Text(verbatim: "Discount"), value: .shown(Text(verbatim: "−₹200")))
    ]
    ThemesPreview {
        PriceBreakdown(
            lines: lines,
            total: Price(amount: 1_240, currencyCode: "INR"),
            savings: Price(amount: 200, currencyCode: "INR")
        )
        .frame(width: 300)
    }
}
