import SwiftUI

/// A compact label in a capsule, such as a tag or a filter, optionally with a symbol.
///
/// A selected chip is drawn in the accent's quiet surface and text colour, and VoiceOver reports it as selected.
/// For a chip people turn on and off, use a `Toggle` with ``ChipToggleStyle``:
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
        ChipChrome(isSelected: isSelected) {
            if let systemImage {
                Label {
                    title
                } icon: {
                    Image(systemName: systemImage)
                }
            } else {
                title
            }
        }
    }
}

/// A toggle drawn as a chip: selected while it's on. VoiceOver reports it as a toggle, and as selected while on.
public struct ChipToggleStyle: ToggleStyle {
    /// Creates the style.
    public init() {}

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            ChipChrome(isSelected: configuration.isOn) {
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

/// A chip's capsule, colours and type, around any label.
private struct ChipChrome<Content: View>: View {
    let isSelected: Bool
    let content: Content

    init(isSelected: Bool, @ViewBuilder content: () -> Content) {
        self.isSelected = isSelected
        self.content = content()
    }

    @Environment(\.theme) private var theme

    var body: some View {
        let palette = theme.palette
        content
            .font(theme.typography.font(.subheadline).weight(.medium))
            .lineLimit(1)
            .foregroundStyle(isSelected ? palette.accent.text : palette.primaryText)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, 6)
            .background(isSelected ? palette.accent.surface : palette.fill, in: Capsule())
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
