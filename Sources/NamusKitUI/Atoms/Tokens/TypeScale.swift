import SwiftUI
#if os(iOS)
import UIKit
#endif

/// How large type in a text style is drawn where a view is, as a multiple of its size at the default text size: the
/// point size the platform sets the style at for the text size, over its point size at the default one; 1 on the Mac,
/// which draws every text size alike.
///
/// ``TextScale`` reads a layout metric's scale, which the platform grows more slowly than type: at the largest size,
/// body text is drawn 3.1 times as large, and a metric 2.8 times. What's part of the glyphs grows as they do, such as
/// the marks Devanagari, Tamil and Telugu draw past a line, so ``TextMarkRoom`` and the room kept as it is read this,
/// and the kit's drawn tests hold how far a script's ink reaches past its frame to it too:
///
/// ```swift
/// @TypeScale(relativeTo: .footnote) private var typeScale
/// ```
@propertyWrapper
package struct TypeScale: DynamicProperty {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let textStyle: Font.TextStyle

    /// The scale of type in `textStyle`.
    package init(relativeTo textStyle: Font.TextStyle = .body) {
        self.textStyle = textStyle
    }

    /// How large type in the style is drawn here, as a multiple of its default size.
    package var wrappedValue: CGFloat {
        Self.scale(of: textStyle, at: dynamicTypeSize)
    }

    /// How large type in `textStyle` is drawn at `textSize`, as a multiple of its size at the default text size.
    package static func scale(of textStyle: Font.TextStyle, at textSize: DynamicTypeSize) -> CGFloat {
        #if os(iOS)
        let style = UIFont.TextStyle(textStyle)
        func pointSize(_ size: DynamicTypeSize) -> CGFloat {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        }
        return pointSize(textSize) / pointSize(.large)
        #else
        return 1
        #endif
    }
}

#if os(iOS)
extension UIFont.TextStyle {
    /// The platform's style for `style`: body for one the platform has no other for. Each is spelled out, one a case.
    fileprivate init(_ style: Font.TextStyle) { // swiftlint:disable:this cyclomatic_complexity
        switch style {
        case .largeTitle: self = .largeTitle
        case .title: self = .title1
        case .title2: self = .title2
        case .title3: self = .title3
        case .headline: self = .headline
        case .subheadline: self = .subheadline
        case .callout: self = .callout
        case .footnote: self = .footnote
        case .caption: self = .caption1
        case .caption2: self = .caption2
        default: self = .body
        }
    }
}
#endif
