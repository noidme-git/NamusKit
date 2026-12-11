import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// NamusKitUI's atoms and molecules the language names, each given the node's properties as its initialiser's
/// arguments.
///
/// A component with a `tap` event is drawn inside a button only when the node holds a list for it, so a chip or a row
/// that does nothing isn't announced as a button.
struct MarkComponentView: View {
    let component: StandardComponent
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        switch component {
        case .avatar, .badge, .chip, .icon, .iconButton, .indicatorDot, .verificationBadge, .imagePlaceholder,
             .ratingSymbol, .deliveryMark:
            marks
        case .priceText, .originalPriceText, .stockStatusText, .timestampText, .durationText, .countText:
            values
        case .qrCodeImage, .listRow, .banner, .emptyState:
            molecules
        default:
            EmptyView()
        }
    }

    // MARK: Marks

    @ViewBuilder private var marks: some View {
        let properties = node.properties
        let tone = StandardValues.tone(properties.string("tone"))
        switch component {
        case .avatar:
            let name = properties.text("name") ?? ""
            let size = StandardValues.avatarSize(properties.string("size"))
            if let systemImage = properties.string("systemImage") {
                Avatar(name, systemImage: systemImage, colorSeed: properties.string("colorSeed"), size: size)
            } else {
                Avatar(name, colorSeed: properties.string("colorSeed"), size: size)
            }
        case .badge:
            if let fraction = properties.number("fraction") {
                Badge(discount: Decimal(fraction), tone: tone ?? .success)
            } else {
                Badge(
                    count: properties.integer("count") ?? 0,
                    maximum: properties.integer("maximum") ?? 99,
                    tone: tone ?? .accent
                )
            }
        case .chip:
            tappable {
                Chip(
                    Text(properties.text("title") ?? ""),
                    systemImage: properties.string("systemImage"),
                    isSelected: properties.bool("isSelected") ?? false,
                    tone: tone
                )
            }
        case .icon:
            let systemImage = properties.string("systemImage") ?? ""
            let coloring = StandardValues.iconColoring(properties.string("coloring"))
            if let name = properties.text("name") {
                Icon(Text(name), systemImage: systemImage, coloring: coloring)
            } else {
                Icon(systemImage: systemImage, coloring: coloring)
            }
        case .iconButton:
            IconButton(
                Text(properties.text("title") ?? ""),
                systemImage: properties.string("systemImage") ?? "",
                style: StandardValues.iconButtonStyle(properties.string("style")),
                role: StandardValues.buttonRole(properties.string("role"))
            ) {
                node.perform("tap")
            }
        case .indicatorDot:
            IndicatorDot(
                isActive: properties.bool("isActive") ?? true,
                tone: tone ?? .accent,
                size: StandardValues.indicatorSize(properties.string("size"))
            )
        case .verificationBadge:
            if let kind = StandardValues.verificationKind(properties.string("kind")) {
                VerificationBadge(
                    kind,
                    showsCaption: properties.bool("showsCaption") ?? false,
                    onExplain: node.handles("explain") ? { node.perform("explain") } : nil
                )
            }
        case .imagePlaceholder:
            ImagePlaceholder(
                StandardValues.placeholderReason(properties.string("reason")),
                accessibilityLabel: properties.text("label").map { Text($0) }
            )
        case .ratingSymbol:
            RatingSymbol(
                fill: min(max(properties.number("fill") ?? 0, 0), 1),
                systemImage: properties.string("systemImage") ?? "star",
                tone: tone ?? .warning
            )
        case .deliveryMark:
            if let status = StandardValues.deliveryStatus(properties.string("status")) {
                DeliveryMark(status, onMedia: properties.bool("onMedia") ?? false)
            }
        default:
            EmptyView()
        }
    }

    // MARK: Values

    @ViewBuilder private var values: some View {
        let properties = node.properties
        switch component {
        case .priceText:
            if let price = StandardValues.price(properties["price"]) {
                PriceText(
                    price,
                    emphasis: StandardValues.priceEmphasis(properties.string("emphasis")),
                    zero: StandardValues.priceZero(properties.string("zero"))
                )
            }
        case .originalPriceText:
            if let price = StandardValues.price(properties["price"]) {
                OriginalPriceText(price, caption: properties.text("caption").map { Text($0) })
            }
        case .stockStatusText:
            if let status = StandardValues.stockStatus(
                properties.string("status"),
                remaining: properties.integer("remaining")
            ) {
                StockStatusText(status)
            }
        case .timestampText:
            if let date = properties.date("date") {
                TimestampText(date, style: StandardValues.timestampStyle(properties.string("style")))
            }
        case .durationText:
            if case .duration(let duration)? = properties["duration"] {
                DurationText(duration)
            }
        case .countText:
            CountText(
                properties.integer("count") ?? 0,
                notation: StandardValues.countNotation(properties.string("notation")),
                isParenthesized: properties.bool("isParenthesized") ?? false
            )
        default:
            EmptyView()
        }
    }

    // MARK: Molecules

    @ViewBuilder private var molecules: some View {
        let properties = node.properties
        switch component {
        case .qrCodeImage:
            QRCodeImage(properties.string("payload") ?? "", label: Text(properties.text("label") ?? ""))
        case .listRow:
            tappable {
                ListRow(
                    Text(properties.text("title") ?? ""),
                    subtitle: properties.text("subtitle").map { Text($0) }
                ) {
                    node.slotView("leading", in: context)
                } trailing: {
                    node.slotView("trailing", in: context)
                }
            }
        case .banner:
            Banner(
                Text(properties.text("title") ?? ""),
                message: properties.text("message").map { Text($0) },
                systemImage: properties.string("systemImage"),
                tone: StandardValues.tone(properties.string("tone")) ?? .accent,
                isPresented: properties.binding("isPresented", as: Bool.self)
            ) {
                node.slotView("actions", in: context)
            }
        case .emptyState:
            EmptyState(
                Text(properties.text("title") ?? ""),
                systemImage: properties.string("systemImage") ?? "",
                description: properties.text("description").map { Text($0) }
            ) {
                node.slotView("actions", in: context)
            }
        default:
            EmptyView()
        }
    }

    /// `content` inside a button that runs the node's `tap`, when the node holds a list for it; otherwise as it is.
    @ViewBuilder private func tappable(@ViewBuilder _ content: () -> some View) -> some View {
        if node.handles("tap") {
            Button { node.perform("tap") } label: { content() }
                .buttonStyle(.plain)
        } else {
            content()
        }
    }
}
