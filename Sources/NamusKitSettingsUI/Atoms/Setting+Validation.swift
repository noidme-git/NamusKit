import Foundation
import NamusKitCore

extension Setting {
    /// What's wrong with how a setting was made, for the registry to leave it out and say why.
    enum DefinitionProblem: String, Sendable {
        case invalidKey = "its key is empty or holds spaces"
        case invalidDefault = "its default isn't one of its own values"
        case duplicateOptions = "two of its options share an ID"
        case invalidRange = "its range isn't finite"
        case invalidStep = "its step isn't a finite number above 0"
        case invalidLength = "its maximum length is below 0"
        case conditionOnItself = "it's shown only when it holds a value itself"
    }

    /// The value as the setting keeps it: checked against the setting's kind, a number rounded to its step, and text
    /// trimmed to one line.
    ///
    /// - Throws: ``SettingsError`` when the setting holds no value, or the value doesn't fit: the wrong kind, a
    ///   number out of range, an option that isn't offered, or text that's too long or empty.
    public func validated(_ value: SettingValue) throws(SettingsError) -> SettingValue {
        switch kind {
        case .toggle:
            guard case .bool = value else { throw .typeMismatch(key) }
            return value
        case .choice(let options, _):
            guard case .text(let id) = value else { throw .typeMismatch(key) }
            guard options.contains(where: { $0.id == id }) else { throw .unknownOption(key) }
            return value
        case .number(let range, let step, _, _):
            guard case .number(let number) = value else { throw .typeMismatch(key) }
            return .number(try Self.validated(number, in: range, step: step, key: key))
        case .text(_, let maximumLength, let allowsEmpty):
            guard case .text(let text) = value else { throw .typeMismatch(key) }
            return .text(try Self.validated(text, maximumLength: maximumLength, allowsEmpty: allowsEmpty, key: key))
        case .link, .action, .info:
            throw .holdsNoValue(key)
        }
    }

    /// What's wrong with how the setting was made, or nil when it can be shown and stored.
    var definitionProblem: DefinitionProblem? {
        guard key.isValid else { return .invalidKey }
        if shownWhen?.key == key { return .conditionOnItself }
        switch kind {
        case .choice(let options, _):
            if Set(options.map(\.id)).count != options.count { return .duplicateOptions }
        case .number(let range, let step, _, _):
            if !range.lowerBound.isFinite || !range.upperBound.isFinite { return .invalidRange }
            if let step, !step.isFinite || step <= 0 { return .invalidStep }
        case .text(_, let maximumLength, _):
            if let maximumLength, maximumLength < 0 { return .invalidLength }
        case .toggle, .link, .action, .info:
            break
        }
        if let defaultValue, (try? validated(defaultValue)) != defaultValue { return .invalidDefault }
        return nil
    }

    /// A number in `range`, rounded to the nearest multiple of `step` from the range's lower bound.
    private static func validated(
        _ number: Double,
        in range: ClosedRange<Double>,
        step: Double?,
        key: SettingKey
    ) throws(SettingsError) -> Double {
        guard number.isFinite, range.contains(number) else { throw .outOfRange(key) }
        guard let step, step.isFinite, step > 0 else { return number }
        var steps = ((number - range.lowerBound) / step).rounded()
        // A range whose upper bound isn't on a step ends at the last step below it.
        if range.lowerBound + steps * step > range.upperBound + step * 1e-9 {
            steps -= 1
        }
        let snapped = range.lowerBound + steps * step
        // A number already on a step stays exactly as it is, so a default such as 0.3 on steps of 0.1 isn't turned
        // into 0.30000000000000004; one that's moved is rounded well below the digits of its step and of the lower
        // bound it counts from, for the same reason.
        if abs(snapped - number) <= step * 1e-9 { return number }
        let wanted = Double(max(decimalPlaces(of: step), decimalPlaces(of: range.lowerBound)) + 6)
        // Rounding past the digits a Double holds at this size would move the number instead of tidying it.
        let held = (log10(9_007_199_254_740_992 / max(abs(snapped), 1))).rounded(.down)
        let digits = min(wanted, held)
        guard digits > 0 else { return min(max(snapped, range.lowerBound), range.upperBound) }
        let scale = pow(10, digits)
        let tidy = (snapped * scale).rounded() / scale
        return min(max(tidy, range.lowerBound), range.upperBound)
    }

    /// How many decimal places `number` is written with, at most 15: 1 for 0.1, 0 for 3, 9 for 0.123456789.
    private static func decimalPlaces(of number: Double) -> Int {
        for places in 0..<15 {
            let scale = pow(10, Double(places))
            if (number * scale).rounded() / scale == number { return places }
        }
        return 15
    }

    /// The text on one line, as long as allowed and not empty unless allowed.
    private static func validated(
        _ text: String,
        maximumLength: Int?,
        allowsEmpty: Bool,
        key: SettingKey
    ) throws(SettingsError) -> String {
        let line = oneLine(text)
        if let maximumLength, line.count > maximumLength { throw .tooLong(key, maximumLength: maximumLength) }
        if line.isEmpty, !allowsEmpty { throw .empty(key) }
        return line
    }

    /// The text without the spaces and line breaks around it, and with each line break inside it a space.
    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
