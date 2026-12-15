import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// The NamusKitUI and SwiftUI values the standard components' enumeration cases name.
///
/// A case the validator let through always maps; an absent property maps to the component's own default.
package enum StandardValues {
    static func tone(_ name: String?) -> Tone? {
        switch name {
        case "accent": .accent
        case "success": .success
        case "warning": .warning
        case "danger": .danger
        default: nil
        }
    }

    static func textRole(_ name: String?) -> TextRole {
        TextRole.allCases.first { "\($0)" == name } ?? .body
    }

    static func horizontalAlignment(_ name: String?) -> HorizontalAlignment {
        switch name {
        case "leading": .leading
        case "trailing": .trailing
        default: .center
        }
    }

    static func verticalAlignment(_ name: String?) -> VerticalAlignment {
        switch name {
        case "top": .top
        case "bottom": .bottom
        case "firstTextBaseline": .firstTextBaseline
        case "lastTextBaseline": .lastTextBaseline
        default: .center
        }
    }

    static func alignment(_ name: String?) -> Alignment {
        switch name {
        case "topLeading": .topLeading
        case "top": .top
        case "topTrailing": .topTrailing
        case "leading": .leading
        case "trailing": .trailing
        case "bottomLeading": .bottomLeading
        case "bottom": .bottom
        case "bottomTrailing": .bottomTrailing
        default: .center
        }
    }

    static func axis(_ name: String?) -> Axis? {
        switch name {
        case "horizontal": .horizontal
        case "vertical": .vertical
        default: nil
        }
    }

    static func scrollAnchor(_ name: String?) -> UnitPoint? {
        switch name {
        case "top": .top
        case "center": .center
        case "bottom": .bottom
        default: nil
        }
    }

    static func buttonRole(_ name: String?) -> ButtonRole? {
        switch name {
        case "destructive": .destructive
        case "cancel": .cancel
        default: nil
        }
    }

    static func avatarSize(_ name: String?) -> Avatar.Size {
        switch name {
        case "small": .small
        case "large": .large
        case "extraLarge": .extraLarge
        default: .medium
        }
    }

    static func iconColoring(_ name: String?) -> Icon.Coloring {
        switch name {
        case "accent": .tone(.accent)
        case "success": .tone(.success)
        case "warning": .tone(.warning)
        case "danger": .tone(.danger)
        case "inherited": .inherited
        default: .neutral
        }
    }

    static func iconButtonStyle(_ name: String?) -> IconButton.Style {
        switch name {
        case "primary": .primary
        case "secondary": .secondary
        case "floating": .floating
        default: .borderless
        }
    }

    static func priceEmphasis(_ name: String?) -> PriceText.Emphasis {
        name == "prominent" ? .prominent : .regular
    }

    static func priceZero(_ name: String?) -> PriceText.Zero {
        name == "amount" ? .amount : .free
    }

    package static func stockStatus(_ name: String?, remaining: Int?) -> StockStatus? {
        switch name {
        case "inStock": .inStock
        case "limited": remaining.map { .limited(remaining: $0) } ?? .inStock
        case "outOfStock": .outOfStock
        case "unavailableHere": .unavailableHere
        default: nil
        }
    }

    static func timestampStyle(_ name: String?) -> TimestampText.Style {
        TimestampText.Style.allCases.first { "\($0)" == name } ?? .relative
    }

    static func countNotation(_ name: String?) -> CountText.Notation {
        name == "compact" ? .compact : .exact
    }

    static func deliveryStatus(_ name: String?) -> DeliveryStatus? {
        switch name {
        case "pending": .pending
        case "sent": .sent
        case "delivered": .delivered
        case "read": .read
        case "failed": .failed
        default: nil
        }
    }

    static func indicatorSize(_ name: String?) -> IndicatorDot.Size {
        switch name {
        case "small": .small
        case "large": .large
        default: .regular
        }
    }

    static func verificationKind(_ name: String?) -> VerificationKind? {
        switch name {
        case "identity": .identity
        case "photo": .photo
        case "phone": .phone
        case "email": .email
        case "purchase": .purchase
        case "seller": .seller
        default: nil
        }
    }

    static func placeholderReason(_ name: String?) -> ImagePlaceholder.Reason {
        switch name {
        case "failed": .failed
        case "concealed": .concealed
        default: .empty
        }
    }

    static func price(_ value: Value?) -> Price? {
        guard case .money(let amount, let currencyCode)? = value else { return nil }
        return Price(amount: amount, currencyCode: currencyCode)
    }
}
