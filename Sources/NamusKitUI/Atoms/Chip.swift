import NamusKitCore
import SwiftUI

/// A compact label on the theme's chip surface, such as a tag or a filter, optionally with a symbol.
///
/// A selected chip is drawn in the accent's colours and leads with a checkmark, in place of its own symbol, so
/// selection never shows by colour alone; VoiceOver reports it as selected. Its shape, edge and padding come from the
/// theme. For a chip people turn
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
/// selected while on. Each change of its value plays the theme's selection haptic.
///
/// It writes to the log under "ui.chip": each tap at info, and each change of its value, by a person or by the app,
/// at debug. Never its label.
public struct ChipToggleStyle: ToggleStyle {
    /// Creates the style.
    public init() {}

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        ChipToggle(configuration: configuration)
    }
}

/// A toggle's chip, its haptic, and what it writes to the log.
struct ChipToggle: View {
    let configuration: ToggleStyleConfiguration

    @EnvironmentLog private var log

    var body: some View {
        Button {
            Self.toggle(configuration.$isOn, events: ChipToggleEvents(log: log))
        } label: {
            ChipChrome(isSelected: configuration.isOn, isInteractive: true, systemImage: nil) {
                configuration.label
            }
            .minimumHitArea()
        }
        .buttonStyle(ChipPressStyle())
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
        .haptic(.selection, trigger: configuration.isOn)
        .onChange(of: configuration.isOn) { _, isOn in
            ChipToggleEvents(log: log).changed(isOn: isOn)
        }
    }

    /// What a tap does: writes it to `events`, then turns `isOn` over.
    static func toggle(_ isOn: Binding<Bool>, events: ChipToggleEvents) {
        events.toggled(isOn: !isOn.wrappedValue)
        isOn.wrappedValue.toggle()
    }
}

/// What a chip toggle writes to the log, under "ui.chip": a tap, through ``ChipToggle/toggle(_:events:)``, and each
/// change of its value.
struct ChipToggleEvents {
    private let log: Log

    /// Events written to `log`, under the chip's category.
    init(log: Log) {
        self.log = log.component(.chip)
    }

    /// A person tapped the chip, turning it on or off.
    func toggled(isOn: Bool) {
        log.info("toggled isOn=\(isOn)")
    }

    /// The chip's value changed, by a person or by the app.
    func changed(isOn: Bool) {
        log.debug("changed isOn=\(isOn)")
    }
}

extension ToggleStyle where Self == ChipToggleStyle {
    /// A toggle drawn as a chip, such as a filter.
    public static var chip: ChipToggleStyle {
        ChipToggleStyle()
    }
}

/// What a chip shows besides its title.
enum ChipLook {
    /// The symbol a selected chip leads with.
    static let selectionSymbol = "checkmark"

    /// The symbol before the title: the checkmark while selected, else the chip's own, if it has one.
    static func symbol(_ systemImage: String?, isSelected: Bool) -> String? {
        isSelected ? selectionSymbol : systemImage
    }
}

/// A chip's surface, type, padding and leading symbol, around any title.
private struct ChipChrome<Title: View>: View {
    let isSelected: Bool
    let isInteractive: Bool
    let systemImage: String?
    let title: Title

    init(isSelected: Bool, isInteractive: Bool = false, systemImage: String?, @ViewBuilder title: () -> Title) {
        self.isSelected = isSelected
        self.isInteractive = isInteractive
        self.systemImage = systemImage
        self.title = title()
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let padding = theme.density.controlPadding(.small)
        HStack(spacing: theme.spacing.xSmall) {
            if let symbol = ChipLook.symbol(systemImage, isSelected: isSelected) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
            }
            title
        }
        .font(theme.typography.font(.subheadline).weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, padding.horizontal)
        .padding(.vertical, padding.vertical)
        .surface(.chip, isSelected: isSelected, isInteractive: isInteractive)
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
