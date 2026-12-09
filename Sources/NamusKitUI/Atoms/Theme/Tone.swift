/// What a colour means: the brand's accent, or a status.
///
/// Components take a tone to colour themselves: a ``PrimaryButtonStyle`` filled with the accent, a
/// ``SecondaryButtonStyle`` on a warning's surface, a ``Badge`` in danger's fill.
public enum Tone: Sendable, Hashable, CaseIterable {
    /// The brand's own colour: the main actions, selection, links.
    case accent
    /// Something went well, or is on: saved, sent, connected.
    case success
    /// Something needs attention but nothing is lost yet.
    case warning
    /// Something failed, or an action deletes or ends something.
    case danger
}

/// A tone's four colours, each guaranteed to read where it is meant to be used.
///
/// Use ``fill`` behind prominent elements with ``onFill`` on top of them; ``surface`` behind quieter ones such as a
/// banner or a selected chip; and ``text`` for the tone's words and icons on any surface of the palette, including
/// its own ``surface``.
public struct ToneColors<Value> {
    /// A strong background: a primary button, a badge, a selected control.
    public var fill: Value
    /// Text and icons on ``fill``.
    public var onFill: Value
    /// A quiet background in the tone: a banner, a secondary button, a selected chip.
    public var surface: Value
    /// The tone as text or an icon on the palette's surfaces and on ``surface``.
    public var text: Value

    /// Creates a tone's colours.
    public init(fill: Value, onFill: Value, surface: Value, text: Value) {
        self.fill = fill
        self.onFill = onFill
        self.surface = surface
        self.text = text
    }

    /// The tone's colours, each transformed.
    public func map<Result>(_ transform: (Value) -> Result) -> ToneColors<Result> {
        ToneColors<Result>(
            fill: transform(fill),
            onFill: transform(onFill),
            surface: transform(surface),
            text: transform(text)
        )
    }

    /// Pairs each colour with the same colour of `other`.
    func zip<Other>(_ other: ToneColors<Other>) -> ToneColors<(Value, Other)> {
        ToneColors<(Value, Other)>(
            fill: (fill, other.fill),
            onFill: (onFill, other.onFill),
            surface: (surface, other.surface),
            text: (text, other.text)
        )
    }
}

extension ToneColors: Sendable where Value: Sendable {}
extension ToneColors: Equatable where Value: Equatable {}
extension ToneColors: Hashable where Value: Hashable {}

/// One value for each tone.
struct ToneValues<Value> {
    var accent: Value
    var success: Value
    var warning: Value
    var danger: Value

    /// Makes the value for each tone.
    init(_ make: (Tone) -> Value) {
        accent = make(.accent)
        success = make(.success)
        warning = make(.warning)
        danger = make(.danger)
    }

    /// The value for `tone`.
    subscript(tone: Tone) -> Value {
        switch tone {
        case .accent: accent
        case .success: success
        case .warning: warning
        case .danger: danger
        }
    }
}

extension ToneValues: Sendable where Value: Sendable {}
extension ToneValues: Equatable where Value: Equatable {}
