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
            throw .invalid([error.diagnostic(file: "", at: .root)])
        }
    }
}

extension FormulaSyntaxError {
    /// The diagnostic for this error, for the formula at `pointer` in `file`. Its message begins with the place in
    /// the formula, counted in characters from 1, when the problem is at one.
    func diagnostic(file: String, at pointer: JSONPointer) -> Diagnostic {
        let code: Diagnostic.Code = switch kind {
        case .syntax: .invalidFormula
        case .tooComplex: .formulaTooComplex
        case .unknownFunction: .unknownFunction
        }
        let place = offset.map { "At character \($0 + 1) of the formula: " } ?? ""
        return Diagnostic(code, file: file, at: pointer, place + message)
    }
}
