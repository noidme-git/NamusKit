import Foundation

extension Linker {
    // MARK: Values

    /// A reader of literals and content, held to the app's types.
    var contentReader: ContentReader {
        ContentReader(
            records: records,
            enumerations: enumerations,
            imageHosts: Set(manifest.value.imageHosts),
            limits: limits
        )
    }

    /// The value a literal gives for `type`, reporting it when it doesn't fit.
    @discardableResult
    mutating func checkLiteral(
        _ literal: Literal,
        fits type: ValueType,
        file: String,
        at pointer: JSONPointer
    ) -> Value? {
        var reader = contentReader
        if let value = reader.read(literal, as: type) { return value }
        let hint: String = switch type.unwrapped {
        case .decimal: " A decimal is written as a string, such as \"499.00\"."
        case .date: " A date is RFC 3339 text with an offset, such as \"2026-12-11T09:30:00Z\"."
        case .duration: " A duration is ISO 8601 text, such as \"PT5M\"."
        case .integer: " An integer is a whole number within ±2⁵³."
        case .named(let name) where enumerations[name] != nil:
            " It's one of: \(enumerations[name]?.cases.map(\.rawValue).joined(separator: ", ") ?? "")."
        default: ""
        }
        report(.typeMismatch, file: file, at: pointer, "This literal isn't a value of type \(type).\(hint)")
        return nil
    }

    /// Reports `duration` as out of range when it's no time, or less, however it's written: a time limit, a wait or a
    /// freshness of no time has always passed already, so each is a time longer than none.
    mutating func checkLongerThanNone(_ duration: Duration?, file: String, at pointer: JSONPointer, _ message: String) {
        guard let duration, duration <= .zero else { return }
        report(.outOfRange, file: file, at: pointer, message)
    }

    /// The type of a formula, reporting it when it doesn't type-check.
    mutating func check(
        _ formula: Formula,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> TypedValue? {
        do {
            return try FormulaTypeChecker(table: table).check(formula, in: context)
        } catch {
            report(error.code, file: file, at: pointer.appending("="), error.message)
            return nil
        }
    }

    /// The type of a formula given where a value of `type` goes, reporting a mismatch. A formula that may have no
    /// value fits an optional place, and a place that isn't required, which gets nothing when it has none.
    @discardableResult
    mutating func check(
        _ formula: Formula,
        fits type: ValueType,
        isRequired: Bool,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> TypedValue? {
        guard let value = check(formula, in: context, file: file, at: pointer) else { return nil }
        let expected = table.checked(type)
        if table.isAssignable(value.type, to: expected) { return value }
        if value.type.isOptional, table.isAssignable(value.type.unwrapped, to: expected.unwrapped) {
            if !isRequired { return value }
            report(
                .optionalNotProven,
                file: file,
                at: pointer.appending("="),
                """
                This value may be missing, and a value is required here. Check it with '!= null &&', put the node \
                inside an if that does, or give a fallback with '??'.
                """
            )
            return nil
        }
        report(
            .typeMismatch,
            file: file,
            at: pointer.appending("="),
            "This formula gives \(value.type); a value of type \(type) goes here."
        )
        return nil
    }

    /// Whether an argument fits `type`, and whether its value is sensitive.
    mutating func checkArgument(
        _ argument: ArgumentValue,
        fits type: ValueType,
        in context: FormulaContext,
        file: String,
        at pointer: JSONPointer
    ) -> (isValid: Bool, isSensitive: Bool) {
        switch argument {
        case .literal(let literal):
            return (checkLiteral(literal, fits: type, file: file, at: pointer) != nil, false)
        case .formula(let formula):
            // A value a remote value chose is only shown; one it only bounds is followed where it's carried.
            if context.remoteReach(of: formula) == .chosen {
                reportRemoteCarried(file: file, at: pointer.appending("="))
            }
            guard
                let value = check(
                    formula,
                    fits: type,
                    isRequired: !type.isOptional,
                    in: context,
                    file: file,
                    at: pointer
                )
            else {
                return (false, false)
            }
            return (true, value.isSensitive)
        }
    }
}
