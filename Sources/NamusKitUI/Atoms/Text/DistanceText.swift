import SwiftUI

/// How far away someone or something is, without saying exactly: "3 km away", "Less than 1 km away", "2 mi away".
///
/// The distance shows in whole kilometres, or whole miles where the locale measures roads in miles, rounded down,
/// and anything under the floor reads "Less than" the floor, so a distance that could place someone never shows.
/// An unknown distance draws nothing.
///
/// ```swift
/// DistanceText(profile.distance)                                     // 3 km away
/// DistanceText(place.distance, floor: Measurement(value: 5, unit: .kilometers))
/// ```
///
/// - States: whole units, under the floor, and unknown.
/// - VoiceOver reads the units in full, such as "3 kilometres away".
///
/// The font and colour are the text's around it; give it a role with `textRole(_:)`. Don't pass a distance the app
/// may not show: rounding hides the exact figure, not the fact. It only draws, and writes nothing to the log: a
/// distance is never logged.
///
/// - Made of: `Text` formatting the distance in whole units of the locale, rounded down.
/// - Used by: ``PlaceRow``, ``ProfileCard``, ``ProfileTile``, and an app's people and places nearby.
public struct DistanceText: View {
    private let distance: Measurement<UnitLength>?
    private let floor: Measurement<UnitLength>

    /// Creates the text of a distance.
    ///
    /// - Parameters:
    ///   - distance: How far away it is; nil when that isn't known, which draws nothing.
    ///   - floor: The least distance shown as a number, rounded up to a whole unit; anything closer reads "Less
    ///     than" it. One kilometre by default.
    public init(
        _ distance: Measurement<UnitLength>?,
        floor: Measurement<UnitLength> = Measurement(value: 1, unit: .kilometers)
    ) {
        self.distance = distance
        self.floor = floor
    }

    @Environment(\.locale) private var locale

    /// The distance, or nothing while it's unknown.
    public var body: some View {
        if let shown = distance.flatMap({ ShownDistance($0, floor: floor, locale: locale) }) {
            DistanceFormat.words(shown, width: .abbreviated, locale: locale)
                .text(in: locale)
                .viewAccessibility(DistanceFormat.accessibility(shown, locale: locale))
        }
    }
}

/// A distance as it may be shown: a whole number of kilometres or miles, rounded down, or less than a floor.
struct ShownDistance: Hashable {
    /// The whole number shown.
    let value: Double
    /// Kilometres, or miles where the locale measures roads in miles.
    let unit: UnitLength
    /// Whether the distance is under the floor, so `value` is the floor, read as "Less than".
    let isBelowFloor: Bool

    /// The distance `distance` shows as in `locale`, with `floor`; nil for a distance that isn't a number or is less
    /// than zero.
    init?(_ distance: Measurement<UnitLength>, floor: Measurement<UnitLength>, locale: Locale) {
        let unit = Self.unit(for: locale)
        let length = distance.converted(to: unit).value
        guard length.isFinite, length >= 0 else { return nil }
        let least = floor.converted(to: unit).value
        let wholeFloor = least.isFinite ? max(least.rounded(.up), 1) : 1
        self.unit = unit
        if length < wholeFloor {
            value = wholeFloor
            isBelowFloor = true
        } else {
            value = length.rounded(.down)
            isBelowFloor = false
        }
    }

    /// Miles where `locale` measures roads in them, as the United States and the United Kingdom do; else
    /// kilometres.
    static func unit(for locale: Locale) -> UnitLength {
        switch locale.measurementSystem {
        case .us, .uk: .miles
        default: .kilometers
        }
    }

    /// The distance as a measurement.
    var measurement: Measurement<UnitLength> {
        Measurement(value: value, unit: unit)
    }
}

/// How the kit words a distance: the one owner of its words, shown and spoken.
enum DistanceFormat {
    /// The style a distance's number and unit are written in, in `width`: whole numbers, the unit as given.
    static func style(_ width: Measurement<UnitLength>.FormatStyle.UnitWidth, locale: Locale)
        -> Measurement<UnitLength>.FormatStyle {
        Measurement<UnitLength>.FormatStyle(
            width: width,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(0))
        )
    }

    /// "3 km away" or "Less than 1 km away", with the unit in `width`, in `locale`.
    static func words(
        _ shown: ShownDistance,
        width: Measurement<UnitLength>.FormatStyle.UnitWidth,
        locale: Locale
    ) -> ViewAccessibility.Words {
        let written = style(width, locale: locale)
        let measurement = shown.measurement
        if shown.isBelowFloor {
            return .kit(LocalizedStringResource(
                "Less than \(measurement, format: written) away",
                locale: locale,
                bundle: #bundle,
                comment: "How far away someone or something is, under the least distance shown: Less than 1 km away."
            ))
        }
        return .kit(LocalizedStringResource(
            "\(measurement, format: written) away",
            locale: locale,
            bundle: #bundle,
            comment: "How far away someone or something is, in whole units: 3 km away."
        ))
    }

    /// What VoiceOver reads: the distance with its unit in full, such as "3 kilometres away"; nothing for an unknown
    /// one, which draws nothing.
    static func accessibility(_ shown: ShownDistance?, locale: Locale) -> ViewAccessibility {
        guard let shown else { return .hidden }
        return .reading(words(shown, width: .wide, locale: locale))
    }
}

#Preview("Distance text") {
    ThemesPreview {
        VStack(alignment: .leading) {
            DistanceText(Measurement(value: 3.8, unit: .kilometers))
            DistanceText(Measurement(value: 0.3, unit: .kilometers))
            DistanceText(Measurement(value: 3.8, unit: .kilometers))
                .environment(\.locale, Locale(identifier: "en_US"))
        }
        .textRole(.secondary)
    }
}
