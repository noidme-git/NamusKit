import NamusKitLanguage

extension StandardComponent {
    /// The enumerations the standard components' properties take, as Swift's cases.
    enum Enumerations {
        static let spacing = EnumerationType("Spacing", cases: [
            "xxSmall", "xSmall", "small", "medium", "large", "xLarge", "xxLarge", "xxxLarge"
        ])
        static let horizontalAlignment = EnumerationType(
            "HorizontalAlignment",
            cases: ["leading", "center", "trailing"]
        )
        static let verticalAlignment = EnumerationType("VerticalAlignment", cases: [
            "top", "center", "bottom", "firstTextBaseline", "lastTextBaseline"
        ])
        static let alignment = EnumerationType("Alignment", cases: [
            "topLeading", "top", "topTrailing", "leading", "center", "trailing", "bottomLeading", "bottom",
            "bottomTrailing"
        ])
        static let axis = EnumerationType("Axis", cases: ["horizontal", "vertical"])
        static let scrollAnchor = EnumerationType("ScrollAnchor", cases: ["top", "center", "bottom"])
        static let textRole = EnumerationType("TextRole", cases: [
            "title", "headline", "body", "caption", "footnote", "secondary", "emphasis", "price", "danger", "label",
            "tag", "display"
        ])
        static let tone = EnumerationType("Tone", cases: ["accent", "success", "warning", "danger"])
        static let buttonStyle = EnumerationType("ButtonStyle", cases: ["primary", "secondary", "text", "cardSurface"])
        static let buttonRole = EnumerationType("ButtonRole", cases: ["destructive", "cancel"])
        static let toggleStyle = EnumerationType("ToggleStyle", cases: ["switch", "chip"])
        static let pickerStyle = EnumerationType("PickerStyle", cases: ["menu", "segmented", "inline"])
        static let progressStyle = EnumerationType("ProgressStyle", cases: ["linear", "ring"])
        static let gaugeStyle = EnumerationType("GaugeStyle", cases: ["linear", "ring", "capacity"])
        static let avatarSize = EnumerationType("AvatarSize", cases: ["small", "medium", "large", "extraLarge"])
        static let iconColoring = EnumerationType("IconColoring", cases: [
            "neutral", "accent", "success", "warning", "danger", "inherited"
        ])
        static let iconButtonStyle = EnumerationType("IconButtonStyle", cases: [
            "borderless", "primary", "secondary", "floating"
        ])
        static let priceEmphasis = EnumerationType("PriceEmphasis", cases: ["regular", "prominent"])
        static let priceZero = EnumerationType("PriceZero", cases: ["free", "amount"])
        static let stockAvailability = EnumerationType("StockAvailability", cases: [
            "inStock", "limited", "outOfStock", "unavailableHere"
        ])
        static let timestampStyle = EnumerationType("TimestampStyle", cases: [
            "relative", "date", "time", "compact", "day", "lastSeen"
        ])
        static let countNotation = EnumerationType("CountNotation", cases: ["exact", "compact"])
        static let deliveryStatus = EnumerationType("DeliveryStatus", cases: [
            "pending", "sent", "delivered", "read", "failed"
        ])
        static let indicatorSize = EnumerationType("IndicatorSize", cases: ["small", "regular", "large"])
        static let verificationKind = EnumerationType("VerificationKind", cases: [
            "identity", "photo", "phone", "email", "purchase", "seller"
        ])
        static let placeholderReason = EnumerationType("PlaceholderReason", cases: ["empty", "failed", "concealed"])

        /// Every enumeration, in a fixed order.
        static let all: [EnumerationType] = [
            spacing, horizontalAlignment, verticalAlignment, alignment, axis, scrollAnchor, textRole, tone,
            buttonStyle, buttonRole, toggleStyle, pickerStyle, progressStyle, gaugeStyle, avatarSize, iconColoring,
            iconButtonStyle, priceEmphasis, priceZero, stockAvailability, timestampStyle, countNotation, deliveryStatus,
            indicatorSize, verificationKind, placeholderReason
        ]
    }
}
