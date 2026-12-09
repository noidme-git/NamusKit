import SwiftUI

/// How far something a person sent has got: a clock while it's being sent, one check once it's sent, two checks once
/// it's delivered, two checks in the read colour once it's read, and a warning mark when sending failed.
///
/// Put it beside the time on the person's own messages. It's an ``Icon`` with a status: small, at the size of the
/// theme's smallest caption at the default text size, and the same at every text size, as the time beside it allows;
/// at the largest text sizes a long press shows it large.
///
/// ```swift
/// DeliveryMark(message.status)                    // on a bubble
/// DeliveryMark(message.status, onMedia: true)     // over a photo, on an overlay surface
/// ```
///
/// - States: the five of ``DeliveryStatus``. The marks are in the palette's colour for marks; read in the accent's
///   colour, failed in danger's. With Differentiate Without Color, read also draws heavier checks, so it never
///   differs from delivered by colour alone. Over media every mark takes the overlay's colour, so there read and
///   delivered look alike unless Differentiate Without Color is on.
/// - VoiceOver reads "Sending", "Sent", "Delivered", "Read" or "Not sent".
///
/// Show ``DeliveryStatus/read`` only when the recipient shares read receipts. Don't use the mark for anything but
/// what the person sent; another person's messages have no status to show. It only draws, and writes nothing to the
/// log: the code that delivers messages logs their delivery.
///
/// - Made of: an ``Icon`` of the status's symbol, single or doubled, in the palette's colour for marks, the
///   accent's once read, or danger's once sending failed.
/// - Used by: an app's outgoing bubbles and media overlays, beside the time.
public struct DeliveryMark: View {
    private let status: DeliveryStatus
    private let isOnMedia: Bool

    /// Creates a delivery mark.
    ///
    /// - Parameters:
    ///   - status: How far the item has got.
    ///   - onMedia: Whether the mark sits over a photo or a video, on a surface over media, where it takes the
    ///     surface's colour; false by default, for a mark on a bubble.
    public init(_ status: DeliveryStatus, onMedia: Bool = false) {
        self.status = status
        isOnMedia = onMedia
    }

    @Environment(\.resolvedTheme) private var theme

    /// The mark.
    public var body: some View {
        let look = DeliveryMarkLook(
            status,
            onMedia: isOnMedia,
            differentiatesWithoutColor: theme.settings.differentiatesWithoutColor
        )
        Icon(name: nil, glyph: look.glyph, coloring: look.coloring, textStyle: DeliveryMarkMetrics.textStyle)
            .fontWeight(look.weight)
            .dynamicTypeSize(DeliveryMarkMetrics.textSize)
            .viewAccessibility(Self.accessibility(for: status))
    }

    /// What VoiceOver reads for `status`: its word, and a large view of the mark on a long press, since the mark
    /// doesn't grow with the text.
    static func accessibility(for status: DeliveryStatus) -> ViewAccessibility {
        var accessibility = ViewAccessibility.reading(.kit(status.spokenName))
        accessibility.showsLargeContentViewer = true
        return accessibility
    }
}

extension DeliveryStatus {
    /// The word VoiceOver reads for the status. Each has a key of its own, as "Read" and "Sent" are also verbs and
    /// "Delivered" a parcel's state, which other words of the kit may need in other forms.
    var spokenName: LocalizedStringResource {
        switch self {
        case .pending:
            LocalizedStringResource(
                "delivery-status.pending",
                defaultValue: "Sending",
                bundle: #bundle,
                comment: "VoiceOver's reading of the mark beside a message that is still being sent."
            )
        case .sent:
            LocalizedStringResource(
                "delivery-status.sent",
                defaultValue: "Sent",
                bundle: #bundle,
                comment: "VoiceOver's reading of the mark beside a message a server or a nearby device has taken."
            )
        case .delivered:
            LocalizedStringResource(
                "delivery-status.delivered",
                defaultValue: "Delivered",
                bundle: #bundle,
                comment: "VoiceOver's reading of the mark beside a message that reached the recipient's device."
            )
        case .read:
            LocalizedStringResource(
                "delivery-status.read",
                defaultValue: "Read",
                bundle: #bundle,
                comment: "VoiceOver's reading of the mark beside a message the recipient has read."
            )
        case .failed:
            LocalizedStringResource(
                "delivery-status.failed",
                defaultValue: "Not sent",
                bundle: #bundle,
                comment: "VoiceOver's reading of the mark beside a message that failed to send."
            )
        }
    }
}

/// What a delivery mark draws for a status: its glyph, the colouring it's drawn in, and its weight.
struct DeliveryMarkLook: Hashable {
    /// The symbol, drawn once or twice.
    let glyph: Icon.Glyph
    /// The colour it's drawn in: the palette's colour for marks, the accent for read, danger for failed; over media,
    /// the colour of the surface it sits on.
    let coloring: Icon.Coloring
    /// How heavy its strokes are: heavier for read with Differentiate Without Color.
    let weight: Font.Weight

    /// The look of `status`, on a bubble or over media, with Differentiate Without Color on or off.
    init(_ status: DeliveryStatus, onMedia: Bool, differentiatesWithoutColor: Bool) {
        let mark: Icon.Coloring = onMedia ? .inherited : .neutral
        switch status {
        case .pending:
            glyph = .symbol("clock")
            coloring = mark
        case .sent:
            glyph = .symbol("checkmark")
            coloring = mark
        case .delivered:
            glyph = .doubled("checkmark")
            coloring = mark
        case .read:
            glyph = .doubled("checkmark")
            coloring = onMedia ? .inherited : .accent
        case .failed:
            glyph = .symbol("exclamationmark.circle.fill")
            coloring = onMedia ? .inherited : .danger
        }
        let showsReadByShape = status == .read && differentiatesWithoutColor
        weight = showsReadByShape ? DeliveryMarkMetrics.heavyWeight : DeliveryMarkMetrics.weight
    }
}

/// A delivery mark's size and weights.
enum DeliveryMarkMetrics {
    /// The text style the glyph is sized to.
    static let textStyle = Font.TextStyle.caption2
    /// The one text size the glyph is drawn at: the default, so it stays the size of the time beside it.
    static let textSize = DynamicTypeSize.large
    /// The weight of the marks.
    static let weight = Font.Weight.semibold
    /// The weight of the read mark where it must differ from delivered by shape.
    static let heavyWeight = Font.Weight.black
}

#Preview("Delivery mark") {
    ThemesPreview {
        ForEach(DeliveryStatus.allCases, id: \.self) { status in
            DeliveryMark(status)
        }
        ForEach(DeliveryStatus.allCases, id: \.self) { status in
            DeliveryMark(status)
                .environment(\._accessibilityDifferentiateWithoutColor, true)
        }
        DeliveryMarksOverMediaPreview()
    }
}

/// Every mark over media, on the surface over media, as they sit on a photo.
private struct DeliveryMarksOverMediaPreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.small) {
            ForEach(DeliveryStatus.allCases, id: \.self) { status in
                DeliveryMark(status, onMedia: true)
            }
        }
        .padding(theme.spacing.small)
        .surface(.overlayOnMedia)
    }
}
