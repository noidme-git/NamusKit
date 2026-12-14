import NamusKitLanguage

/// The components the renderer draws itself: SwiftUI's layout and standard controls, styled by NamusKitUI, the
/// NamusKitUI components the language names, and the renderer's own layout nodes.
///
/// Each case's raw value is the component type a definition writes, and ``schema`` is what the validator checks a node
/// of it against. A node's properties are its Swift initialiser's labels, its first unlabelled argument named for its
/// role (`title`, `name`, `price`, `status`), and its enumerations are the Swift cases, so a definition reads like the
/// Swift it becomes.
enum StandardComponent: String, CaseIterable, Sendable {
    // Layout
    case vStack = "VStack"
    case hStack = "HStack"
    case zStack = "ZStack"
    case lazyVStack = "LazyVStack"
    case lazyVGrid = "LazyVGrid"
    case scrollView = "ScrollView"
    case list = "List"
    case section = "Section"
    case spacer = "Spacer"
    case separator = "Separator"
    case sideBySide = "SideBySide"
    case flowStack = "FlowStack"
    // Standard controls
    case text = "Text"
    case button = "Button"
    case toggle = "Toggle"
    case stepper = "Stepper"
    case textField = "TextField"
    case picker = "Picker"
    case progressView = "ProgressView"
    case gauge = "Gauge"
    // NamusKitUI marks and values
    case avatar = "Avatar"
    case badge = "Badge"
    case chip = "Chip"
    case icon = "Icon"
    case iconButton = "IconButton"
    case priceText = "PriceText"
    case originalPriceText = "OriginalPriceText"
    case stockStatusText = "StockStatusText"
    case timestampText = "TimestampText"
    case durationText = "DurationText"
    case countText = "CountText"
    case ratingSymbol = "RatingSymbol"
    case deliveryMark = "DeliveryMark"
    case indicatorDot = "IndicatorDot"
    case verificationBadge = "VerificationBadge"
    case imagePlaceholder = "ImagePlaceholder"
    // NamusKitUI blocks: a code, a row, a banner, an empty state
    case qrCodeImage = "QRCodeImage"
    case listRow = "ListRow"
    case banner = "Banner"
    case emptyState = "EmptyState"

    /// Whether the component only lays out the nodes it holds, as stacks, grids, lists and sections do: with a label,
    /// it's a group VoiceOver reads its parts inside.
    var isLayout: Bool {
        switch self {
        case .vStack, .hStack, .zStack, .lazyVStack, .lazyVGrid, .scrollView, .list, .section, .sideBySide,
             .flowStack:
            true
        default:
            false
        }
    }

    /// The component type definitions write.
    var type: ComponentType {
        ComponentType(stringLiteral: rawValue)
    }

    /// The standard component of `type`, or nil for one the renderer doesn't draw itself.
    init?(_ type: ComponentType) {
        self.init(rawValue: type.rawValue)
    }
}
