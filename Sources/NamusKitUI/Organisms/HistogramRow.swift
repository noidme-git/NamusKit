import NamusKitCore
import SwiftUI

/// One bar of a distribution, such as the five-star share of a product's ratings: its words, its count, and a bar
/// filled to its share of the whole.
///
/// The words and the count sit in a line above the bar, as a ``CapacityGaugeStyle`` gauge lays them out, and the bar
/// fills to `fraction`, kept within 0 and 1, in the accent unless ``HistogramRowTokens`` give another tone. A row with
/// no count draws an empty bar and "0". Given an action, the whole row is a button, such as one that filters reviews to
/// its stars; selected, it sits on the theme's selected chip surface, edged where the theme outlines selection, and
/// VoiceOver hears it as selected, so the state shows by more than colour.
///
/// ```swift
/// ForEach(summary.buckets) { bucket in
///     HistogramRow(
///         Text("\(bucket.stars) ★"),
///         fraction: bucket.share,
///         count: bucket.count,
///         noun: { Text("^[\($0) rating](inflect: true)") },
///         bucket: bucket.stars,
///         isSelected: filter == bucket.stars
///     ) {
///         filter = bucket.stars
///     }
/// }
/// ```
///
/// VoiceOver reads a row as one element: its words, then its count with the app's noun and its share as a whole
/// percentage, rounded down, such as "5 stars, 812 ratings, 67 percent"; a row with an action is a button, which Voice
/// Control answers to by its words, and which shows the theme's focus ring under a keyboard.
///
/// It writes to the log under "ui.histogram-row": at info when a person taps it, and at debug when the app selects or
/// deselects it, with its bucket: never its words, count or share.
///
/// Don't use it for progress that moves on its own, such as a download: that's a `ProgressView`. Don't use it for a
/// value with no whole to be a share of.
///
/// - Made of: a `Gauge` in ``CapacityGaugeStyle``, labelled by the app's words and a ``CountText``, on the theme's chip
///   surface while selected.
/// - Used by: ``RatingBreakdown``, and an app's poll results.
public struct HistogramRow: View {
    private let title: Text
    private let fraction: Double
    private let count: Int
    private let noun: ((Int) -> Text)?
    private let bucket: Int
    private let isSelected: Bool
    private let action: (() -> Void)?

    /// Creates a row titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the row counts, such as "5 ★".
    ///   - fraction: Its share of the whole, from 0 to 1.
    ///   - count: How many it counts.
    ///   - noun: What's counted, in the app's words, in the form the count needs, such as "ratings". None by default.
    ///   - bucket: Which bar of the distribution it is, such as 5 for five stars: what the log writes.
    ///   - isSelected: Whether the row is selected, such as the filter applied.
    ///   - action: What tapping the row does; nil for a row people don't act on.
    public init(
        _ titleKey: LocalizedStringKey,
        fraction: Double,
        count: Int,
        noun: ((Int) -> Text)? = nil,
        bucket: Int,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: Text(titleKey),
            fraction: fraction,
            count: count,
            noun: noun,
            bucket: bucket,
            isSelected: isSelected,
            action: action
        )
    }

    /// Creates a row titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        fraction: Double,
        count: Int,
        noun: ((Int) -> Text)? = nil,
        bucket: Int,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: Text(titleResource),
            fraction: fraction,
            count: count,
            noun: noun,
            bucket: bucket,
            isSelected: isSelected,
            action: action
        )
    }

    /// Creates a row titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        fraction: Double,
        count: Int,
        noun: ((Int) -> Text)? = nil,
        bucket: Int,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: Text(title),
            fraction: fraction,
            count: count,
            noun: noun,
            bucket: bucket,
            isSelected: isSelected,
            action: action
        )
    }

    /// Creates a row titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the row counts, such as "5 ★".
    ///   - fraction: Its share of the whole, from 0 to 1.
    ///   - count: How many it counts.
    ///   - noun: What's counted, in the app's words, in the form the count needs. None by default.
    ///   - bucket: Which bar of the distribution it is: what the log writes.
    ///   - isSelected: Whether the row is selected.
    ///   - action: What tapping the row does; nil for a row people don't act on.
    public init(
        _ title: Text,
        fraction: Double,
        count: Int,
        noun: ((Int) -> Text)? = nil,
        bucket: Int,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            fraction: fraction,
            count: count,
            noun: noun,
            bucket: bucket,
            isSelected: isSelected,
            action: action
        )
    }

    private init(
        title: Text,
        fraction: Double,
        count: Int,
        noun: ((Int) -> Text)?,
        bucket: Int,
        isSelected: Bool,
        action: (() -> Void)?
    ) {
        self.title = title
        self.fraction = fraction
        self.count = count
        self.noun = noun
        self.bucket = bucket
        self.isSelected = isSelected
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let tokens = theme.components.histogramRow
        let shape = SurfaceShape.roundedRectangle(radius: theme.corners.small)
        let accessibility = HistogramRowLook.accessibility(
            title: title,
            value: HistogramRowLook.value(count: count, noun: noun, fraction: fraction),
            isSelected: isSelected,
            isInteractive: action != nil
        )
        Group {
            if let action {
                Button {
                    HistogramRowLook.tap(bucket: bucket, events: HistogramRowEvents(log: log), action: action)
                } label: {
                    content(tokens: tokens, shape: shape)
                }
                .buttonStyle(MarkButtonStyle(focusShape: shape))
            } else {
                content(tokens: tokens, shape: shape)
            }
        }
        .viewAccessibility(accessibility)
        .onChange(of: isSelected) { _, isSelected in
            HistogramRowEvents(log: log).selected(bucket: bucket, isSelected: isSelected)
        }
    }

    /// The words, the count and the bar, padded, on the selected surface while selected.
    private func content(tokens: HistogramRowTokens, shape: SurfaceShape) -> some View {
        Gauge(value: HistogramRowLook.shownFraction(fraction)) {
            title
        } currentValueLabel: {
            CountText(count, noun: noun)
        }
        .gaugeStyle(.capacity(tone: tokens.tone ?? .accent))
        .padding(TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.xSmall))
        .background {
            if isSelected {
                Color.clear.surface(
                    SurfaceRequest(role: .chip, isSelected: true, selectedTone: tokens.selectedTone ?? .accent),
                    in: shape
                )
            }
        }
        .contentShape(shape)
    }
}

/// What a histogram row shows, what VoiceOver hears of it, and what a tap does.
@MainActor
enum HistogramRowLook {
    /// The share the bar fills to: `fraction` within 0 and 1, and 0 where it isn't a number.
    static func shownFraction(_ fraction: Double) -> Double {
        fraction.shownFraction ?? 0
    }

    /// What VoiceOver reads as a row's value: its count with the app's noun, then its share as a whole percentage,
    /// rounded down, such as "812 ratings, 67 percent".
    static func value(count: Int, noun: ((Int) -> Text)?, fraction: Double) -> Text? {
        SpokenList.joined([
            CountText.spokenText(count, noun: noun),
            PercentReading.spokenText(shownFraction(fraction))
        ])
    }

    /// What VoiceOver hears of a row: its words, then `value`, as one element, selected while it is. A row people act
    /// on is the button the system reads; one they don't is one element read only by these words.
    static func accessibility(title: Text, value: Text?, isSelected: Bool, isInteractive: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: isInteractive ? .asDrawn : .ignoringParts,
            label: .words(.given(title)),
            value: value.map(ViewAccessibility.Words.given),
            traits: isSelected ? .isSelected : [],
            inputLabels: isInteractive ? [.given(title)] : []
        )
    }

    /// What a tap does: writes it to `events`, with the row's bucket, then runs `action`.
    static func tap(bucket: Int, events: HistogramRowEvents, action: () -> Void) {
        events.tapped(bucket: bucket)
        action()
    }
}

/// What a histogram row writes to the log, under "ui.histogram-row": a person tapping it, and the app selecting it,
/// with its bucket.
struct HistogramRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.histogram-row"

    /// Events written to `log`, under the histogram row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the row of `bucket`.
    func tapped(bucket: Int) {
        log.info("tapped bucket=\(bucket)")
    }

    /// The app selected or deselected the row of `bucket`.
    func selected(bucket: Int, isSelected: Bool) {
        log.debug("selected bucket=\(bucket) isSelected=\(isSelected)")
    }
}

#Preview("Histogram row") {
    ThemesPreview {
        VStack(spacing: 4) {
            HistogramRow(String("5 ★"), fraction: 0.67, count: 812, bucket: 5) {}
            HistogramRow(String("4 ★"), fraction: 0.21, count: 254, bucket: 4, isSelected: true) {}
            HistogramRow(String("1 ★"), fraction: 0, count: 0, bucket: 1)
        }
        .frame(width: 220)
    }
}
