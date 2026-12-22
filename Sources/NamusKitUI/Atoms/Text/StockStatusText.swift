import SwiftUI

/// Whether something can be bought, in words: "In stock", "Only 3 left", "Out of stock", "Not available here"; and for
/// something still to come, "Coming soon" or "Pre-order", with the day on a line under them where the app knows it:
/// "3 Jan", or "Ships 3 Jan".
///
/// The words carry the status, so it never shows by colour alone; each status also takes its tone's text colour:
/// success in stock, a warning for a few left, danger when it's out, and the quieter text colour where it isn't sold
/// or is still to come, which is news, never a warning. The view shows only the status the app gives: it never makes
/// up a count or a day to hurry anyone, and a count of none or less reads "Out of stock". A day is written short, as
/// ``TimestampText`` writes a date, with its year where it isn't this year's, and the view updates as a new year
/// starts. It only draws, and writes nothing to the log.
///
/// ```swift
/// StockStatusText(product.stock)
/// StockStatusText(.preOrder(shipsOn: release.date))   // Pre-order, Ships 3 Jan
/// ```
///
/// VoiceOver reads it as one element: its words, which say the status, so its colour adds to them and never stands
/// alone, then the full day where it names one, whenever it's read: "Pre-order, Ships Sunday, 3 January 2027". Its
/// words and its day wrap at the largest text sizes, and never shorten. Don't use it for where an order is: that's the
/// app's step bar or its own words.
///
/// - Made of: the status's words in a text role and its tone's colour, with the day on a line under them.
/// - Used by: ``CartRow``, ``DealCard``, ``DeliveryCheck``, ``ProductCard``, ``VariantPicker``,
///   ``BundlePicker``'s rows, and an app's products.
public struct StockStatusText: View {
    private let status: StockStatus

    /// Creates the text of a stock status.
    ///
    /// - Parameter status: Whether it can be bought now, as the app knows it.
    public init(_ status: StockStatus) {
        self.status = status
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    /// The status.
    public var body: some View {
        let phrase = StockPhrase(status)
        TimelineView(CalendarBoundarySchedule(phrase.updateUnit, calendar: calendar, timeZone: timeZone)) { context in
            VStack(alignment: .leading, spacing: 0) {
                phrase.text
                let line = phrase.dateLine(now: context.date, calendar: calendar, timeZone: timeZone, locale: locale)
                if let line {
                    line.text(in: locale)
                }
            }
        }
        .foregroundStyle(phrase.color(in: theme.palette))
        .textRole(.secondary)
        .viewAccessibility(phrase.accessibility(calendar: calendar, timeZone: timeZone, locale: locale))
    }
}

/// What a stock status says.
enum StockPhrase: Hashable {
    /// "In stock".
    case inStock
    /// "Only 3 left".
    case onlyLeft(Int)
    /// "Out of stock".
    case outOfStock
    /// "Not available here".
    case unavailableHere
    /// "Coming soon", with the day it goes on sale where the app knows it.
    case comingSoon(Date?)
    /// "Pre-order", with the day it ships where the app knows it.
    case preOrder(Date?)

    /// What `status` says, once a limited stock with none left counts as out of stock.
    init(_ status: StockStatus) {
        switch status.resolved {
        case .inStock: self = .inStock
        case .limited(let remaining): self = .onlyLeft(remaining)
        case .outOfStock: self = .outOfStock
        case .unavailableHere: self = .unavailableHere
        case .comingSoon(let day): self = .comingSoon(day)
        case .preOrder(let day): self = .preOrder(day)
        }
    }

    /// The phrase's colour in `palette`: a text colour, so it reads on every surface.
    func color<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .inStock: palette.success.text
        case .onlyLeft: palette.warning.text
        case .outOfStock: palette.danger.text
        case .unavailableHere, .comingSoon, .preOrder: palette.secondaryText
        }
    }

    /// The phrase's words.
    var text: Text {
        Text(words)
    }

    /// The phrase's words in the kit's String Catalog, where a count takes the form its language gives that number.
    var words: LocalizedStringResource {
        switch self {
        case .inStock:
            LocalizedStringResource("In stock", bundle: #bundle, comment: "A product's stock: it can be bought now.")
        case .onlyLeft(let remaining):
            LocalizedStringResource(
                "Only \(remaining) left",
                bundle: #bundle,
                comment: """
                    A product's stock when the shop has only a few left, such as Only 3 left. The one form is for a \
                    single item.
                    """
            )
        case .outOfStock:
            LocalizedStringResource(
                "Out of stock",
                bundle: #bundle,
                comment: "A product's stock: sold out, so it can't be bought now."
            )
        case .unavailableHere:
            LocalizedStringResource(
                "Not available here",
                bundle: #bundle,
                comment: "A product's stock: it's sold, but not where the person is, such as outside the delivery area."
            )
        case .comingSoon:
            LocalizedStringResource(
                "Coming soon",
                bundle: #bundle,
                comment: "A product's stock: it isn't on sale yet, so it can't be ordered now."
            )
        case .preOrder:
            LocalizedStringResource(
                "Pre-order",
                bundle: #bundle,
                comment: "A product's stock: it isn't out yet, but it can be ordered now, to be sent when it's out."
            )
        }
    }

    /// The day the phrase names: when it goes on sale, or when it ships; nil where it names none.
    var day: Date? {
        switch self {
        case .comingSoon(let day), .preOrder(let day): day
        case .inStock, .onlyLeft, .outOfStock, .unavailableHere: nil
        }
    }

    /// The unit of time whose starts change what the phrase shows, so the view updates at them: a date's, each year,
    /// where it names a day; nil where it names none, and never changes.
    var updateUnit: Calendar.Component? {
        day == nil ? nil : TimestampText.Style.date.updateUnit
    }

    /// The line under the words where the phrase names a day, as it shows at `now`: the day, "3 Jan", or the day it
    /// ships, "Ships 3 Jan", written as the kit writes a date, with the year where it isn't `now`'s; nil where it
    /// names none.
    func dateLine(now: Date, calendar: Calendar, timeZone: TimeZone, locale: Locale) -> ViewAccessibility.Words? {
        guard let day else { return nil }
        let style = TimestampFormat.dateStyle(for: day, now: now, calendar: calendar, timeZone: timeZone)
        return dayWords(day, format: style.locale(locale), locale: locale)
    }

    /// What VoiceOver reads: the words, then, where the phrase names a day, the full day with its weekday and year, so
    /// it never depends on when it's read: "Pre-order, Ships Sunday, 3 January 2027". One element read by its words
    /// whatever the phrase, so a status that changes while it shows keeps the view's structure.
    func accessibility(calendar: Calendar, timeZone: TimeZone, locale: Locale) -> ViewAccessibility {
        guard let day else { return .reading(.kit(words)) }
        let style = TimestampFormat.spokenDayStyle(calendar: calendar, timeZone: timeZone).locale(locale)
        let spokenDay = dayWords(day, format: style, locale: locale).text(in: locale)
        return .reading(.given(SpokenList.joined([text, spokenDay]) ?? text))
    }

    /// `day` written in `style`: after "Ships" for a pre-order, and on its own where something comes soon.
    private func dayWords(_ day: Date, format style: Date.FormatStyle, locale: Locale) -> ViewAccessibility.Words {
        guard case .preOrder = self else { return .formatted(day, format: style) }
        return .kit(
            LocalizedStringResource(
                "Ships \(day, format: style)",
                locale: locale,
                bundle: #bundle,
                comment: """
                    Under a product's stock, Pre-order: the day it will be sent, already written as the language \
                    writes a date, such as Ships 3 Jan, or Ships Sunday, 3 January 2027 where VoiceOver reads it.
                    """
            )
        )
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            StockStatusText(.inStock)
            StockStatusText(.limited(remaining: 3))
            StockStatusText(.outOfStock)
            StockStatusText(.unavailableHere)
            StockStatusText(.comingSoon(on: nil))
            StockStatusText(.preOrder(shipsOn: .now.addingTimeInterval(14 * 24 * 60 * 60)))
        }
    }
}
