import SwiftUI

/// A compact label in a capsule, such as a tag or a filter, optionally with a symbol.
///
/// A selected chip is drawn in the accent's quiet surface and text colour and leads with a checkmark, in place of
/// its own symbol, so selection never shows by colour alone; VoiceOver reports it as selected. For a chip people turn
/// on and off, use a `Toggle` with ``ChipToggleStyle``:
///
/// ```swift
/// Chip("Design", systemImage: "paintbrush")
/// Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)
/// ```
public struct Chip: View {
    private let title: Text
    private let systemImage: String?
    private let isSelected: Bool

    /// Creates a chip titled by a localized string from the app's main bundle.
    public init(_ titleKey: LocalizedStringKey, systemImage: String? = nil, isSelected: Bool = false) {
        self.init(title: Text(titleKey), systemImage: systemImage, isSelected: isSelected)
    }

    /// Creates a chip titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, systemImage: String? = nil, isSelected: Bool = false) {
        self.init(title: Text(titleResource), systemImage: systemImage, isSelected: isSelected)
    }

    /// Creates a chip titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, systemImage: String? = nil, isSelected: Bool = false) {
        self.init(title: Text(title), systemImage: systemImage, isSelected: isSelected)
    }

    private init(title: Text, systemImage: String?, isSelected: Bool) {
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
    }

    /// The chip.
    public var body: some View {
        ChipChrome(isSelected: isSelected, systemImage: systemImage) {
            title
        }
    }
}

/// A toggle drawn as a chip: selected, with a checkmark, while it's on. VoiceOver reports it as a toggle, and as
/// selected while on.
public struct ChipToggleStyle: ToggleStyle {
    /// Creates the style.
    public init() {}

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ChipChrome(isSelected: configuration.isOn, systemImage: nil) {
                configuration.label
            }
            .minimumHitArea()
        }
        .buttonStyle(ChipPressStyle())
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
    }
}

extension ToggleStyle where Self == ChipToggleStyle {
    /// A toggle drawn as a chip, such as a filter.
    public static var chip: ChipToggleStyle {
        ChipToggleStyle()
    }
}

/// What a chip shows besides its title, and its colours, selected or not.
enum ChipLook {
    /// The symbol a selected chip leads with.
    static let selectionSymbol = "checkmark"

    /// The symbol before the title: the checkmark while selected, else the chip's own, if it has one.
    static func symbol(_ systemImage: String?, isSelected: Bool) -> String? {
        isSelected ? selectionSymbol : systemImage
    }

    /// The capsule's fill and the colour of what's on it: the accent's quiet surface and text colour while
    /// selected, else the neutral fill and the primary text colour. Each reads on its fill.
    static func colors<Value>(isSelected: Bool, in palette: Palette<Value>) -> (fill: Value, content: Value) {
        isSelected ? (palette.accent.surface, palette.accent.text) : (palette.fill, palette.primaryText)
    }
}

/// A chip's capsule, colours, type and leading symbol, around any title.
private struct ChipChrome<Title: View>: View {
    let isSelected: Bool
    let systemImage: String?
    let title: Title

    init(isSelected: Bool, systemImage: String?, @ViewBuilder title: () -> Title) {
        self.isSelected = isSelected
        self.systemImage = systemImage
        self.title = title()
    }

    @Environment(\.theme) private var theme

    var body: some View {
        let colors = ChipLook.colors(isSelected: isSelected, in: theme.palette)
        HStack(spacing: Spacing.xSmall) {
            if let symbol = ChipLook.symbol(systemImage, isSelected: isSelected) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
            }
            title
        }
        .font(theme.typography.font(.subheadline).weight(.medium))
        .lineLimit(1)
        .foregroundStyle(colors.content)
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, 6)
        .background(colors.fill, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A chip under the finger: it dims.
private struct ChipPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
    }
}
