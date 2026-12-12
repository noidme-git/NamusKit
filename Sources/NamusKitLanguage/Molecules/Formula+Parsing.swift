extension Formula {
    /// The formula written as `source`, such as `screen.quantity + 1`.
    ///
    /// - Throws: ``LanguageError/invalid(_:)`` with one diagnostic, `invalidFormula`, `unknownFunction` or
    ///   `formulaTooComplex`, when the text breaks the grammar or the limits. Types aren't checked here: the
    ///   ``Validator`` checks them against the declarations the formula reads.
    public init(parsing source: String, limits: Limits = .standard) throws(LanguageError) {
        var parser = FormulaParser(limits: limits)
        do {
            self.init(source: source, syntax: try parser.parse(source))
        } catch {
            throw .invalid([error.diagnostic(in: source, file: "", at: .root)])
        }
    }
}

extension FormulaSyntaxError {
    /// The diagnostic for this error in `source`, the formula at `pointer` in `file`. When the problem is at a place,
    /// the diagnostic's ``Diagnostic/formulaOffset`` holds it in Unicode scalars, and its message begins with it in
    /// characters from 1, as a person counts them.
    func diagnostic(in source: String, file: String, at pointer: JSONPointer) -> Diagnostic {
        let code: Diagnostic.Code = switch kind {
        case .syntax: .invalidFormula
        case .tooComplex: .formulaTooComplex
        case .unknownFunction: .unknownFunction
        }
        let place = offset.map { offset in
            "At character \(Self.characterCount(in: source, beforeScalar: offset) + 1) of the formula: "
        }
        return Diagnostic(code, file: file, at: pointer, (place ?? "") + message, formulaOffset: offset)
    }

    /// How many characters of `source` come before its Unicode scalar at `offset`; all of them when `offset` is at or
    /// past its end.
    private static func characterCount(in source: String, beforeScalar offset: Int) -> Int {
        let scalars = source.unicodeScalars
        guard let index = scalars.index(scalars.startIndex, offsetBy: offset, limitedBy: scalars.endIndex) else {
            return source.count
        }
        return source[..<index].count
    }
}
