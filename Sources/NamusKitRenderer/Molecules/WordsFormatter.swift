import Foundation
import NamusKitLanguage

/// Places a sentence's arguments in its format, holding every format specifier to the value it places.
///
/// A format comes from the app's String Catalog, but the renderer still treats it as untrusted: `String(format:)`
/// reads each argument as its specifier says, so a specifier that doesn't fit its value, or one that reads memory
/// (`%s`, `%p`, `%n`), would be a crash or worse. Each argument is converted to the kind its specifier reads, a
/// value that can't be is refused, and so is a format with a specifier outside the safe list, or one that names an
/// argument the words weren't given. Text placed by `%@` is shown as it is, once it holds to the language's
/// `ContentRules` (no control character, no bidi override): content can't become a key or Markdown, or reorder the
/// words around it.
///
/// A whole number is read as the C type its specifier names, and one that doesn't fit is refused rather than printed
/// wrongly: `%d` and `%i` read 32 bits, and 64 after the length modifiers String Catalogs write for them (`l`, `ll`,
/// `q`, `j`, `z`, `t`), as in `%lld`. An unsigned specifier (`%u`, `%o`, `%x`, `%X`) takes only the numbers from 0
/// that its signed twin holds: Foundation prints a negative number, and with a locale a `%u` past `Int32.max`, as a
/// wrong large one. `h` and `hh` are refused, as they print a number in 16 or 8 bits (70,000 as 4,464), and so is `L`,
/// which reads a long double. A field width or a precision past the limit the renderer is given, or past the longest
/// the words may be, is refused before anything is formatted, so a format can't make the formatter allocate a field of
/// any size it names, however high an app sets that limit.
///
/// A plural variable (`%#@count@`) takes a whole number, which the catalog's plural rules choose the form by: its
/// inner format reads a whole number (`%lld`), so a fraction is refused rather than read as the wrong bits. `%c` is
/// refused too: it places any character a number names, a control or a bidi override among them.
enum WordsFormatter {
    /// The kinds of value a specifier reads.
    enum Kind: Equatable {
        /// `%@`: text.
        case object
        /// `%d`, `%lld`, `%u` and the like: a whole number, in 64 bits when `isWide` and in 32 otherwise, and only one
        /// from 0 when `isUnsigned`.
        case wholeNumber(isWide: Bool, isUnsigned: Bool)
        /// `%f`, `%g` and the like: a double.
        case double
        /// `%#@name@`: a plural variable, which takes the whole number it counts.
        case variable
    }

    /// The words: `format` with `arguments` placed, formatted for `locale`; nil when the format or an argument is
    /// refused, or the result is longer than `maximumLength` characters.
    ///
    /// - Parameter maximumWidth: The widest field, and the most digits after the point, a specifier may ask for. The
    ///   words' length bounds both too, whatever this is: a field wider than the words may be could never be shown,
    ///   and no specifier needs a precision that long, so neither is built only to be refused.
    static func format(
        _ format: String,
        arguments: [Value],
        locale: Locale,
        maximumLength: Int,
        maximumWidth: Int
    ) -> String? {
        let widest = min(maximumWidth, maximumLength)
        guard let kinds = specifiers(in: format, maximumWidth: widest) else { return nil }
        guard kinds.keys.allSatisfy({ $0 <= arguments.count }) else { return nil }
        var placed: [any CVarArg] = []
        let highest = kinds.keys.max() ?? 0
        for position in 0..<highest {
            guard let kind = kinds[position + 1],
                  let argument = convert(arguments[position], to: kind, locale: locale) else { return nil }
            placed.append(argument)
        }
        let words = String(format: format, locale: locale, arguments: placed)
        return words.count <= maximumLength ? words : nil
    }

    /// The kind each argument position is read as, from 1; nil when the format holds a specifier outside the safe
    /// list, a width or precision read from an argument or past `maximumWidth`, or one position read as two kinds.
    static func specifiers(in format: String, maximumWidth: Int) -> [Int: Kind]? {
        let scalars = Array(format.unicodeScalars)
        var kinds: [Int: Kind] = [:]
        var next = 1
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "%" else {
                index += 1
                continue
            }
            index += 1
            if index < scalars.count, scalars[index] == "%" {
                index += 1
                continue
            }
            guard let specifier = readSpecifier(in: scalars, at: &index, maximumWidth: maximumWidth) else {
                return nil
            }
            let place = specifier.position ?? next
            if specifier.position == nil { next += 1 }
            if let earlier = kinds[place], earlier != specifier.kind { return nil }
            kinds[place] = specifier.kind
        }
        return kinds
    }

    /// Reads the specifier that starts at `index`, just after its `%`, and leaves `index` after its conversion: the
    /// position it names, if any, and the kind it reads. Nil when it's outside the safe list, or its width or
    /// precision is read from an argument or is past `maximumWidth`.
    private static func readSpecifier(
        in scalars: [Unicode.Scalar],
        at index: inout Int,
        maximumWidth: Int
    ) -> (position: Int?, kind: Kind)? {
        // An explicit position: one to three digits, then `$`.
        var position: Int?
        var end = index
        var digits = 0
        while end < scalars.count, end - index < 3, ("0"..."9").contains(scalars[end]) {
            digits = digits * 10 + Int(scalars[end].value - 48)
            end += 1
        }
        if end > index, end < scalars.count, scalars[end] == "$" {
            guard digits > 0 else { return nil }
            position = digits
            index = end + 1
        }
        // Flags: `#` before `@` makes a plural variable.
        var isVariable = false
        while index < scalars.count, "-+ #0'".unicodeScalars.contains(scalars[index]) {
            if scalars[index] == "#" { isVariable = true }
            index += 1
        }
        guard readWidthAndPrecision(in: scalars, at: &index, maximum: maximumWidth) else { return nil }
        // The length modifier, then the conversion. A width or precision read from an argument, `*`, stops both and
        // is no conversion, so it's refused with the rest outside the safe list.
        var modifier = ""
        while index < scalars.count, "hlqLzjt".unicodeScalars.contains(scalars[index]) {
            modifier.unicodeScalars.append(scalars[index])
            index += 1
        }
        guard index < scalars.count,
              let read = kind(of: scalars[index], modifier: modifier, isVariable: isVariable) else { return nil }
        index += 1
        return (position, read)
    }

    /// Reads the width and the precision a specifier names at `index`, each a run of digits and the precision after a
    /// point, and leaves `index` after them. Returns false when either is larger than `maximum`, so a format can't
    /// make the formatter allocate a field of any size it names. Each digit is checked against `maximum` before it's
    /// added, so no run of digits overflows, whatever `maximum` is, `Int.max` included.
    private static func readWidthAndPrecision(
        in scalars: [Unicode.Scalar],
        at index: inout Int,
        maximum: Int
    ) -> Bool {
        var number = 0
        while index < scalars.count, scalars[index] == "." || ("0"..."9").contains(scalars[index]) {
            if scalars[index] == "." {
                number = 0
            } else {
                let digit = Int(scalars[index].value - 48)
                guard digit <= maximum, number <= (maximum - digit) / 10 else { return false }
                number = number * 10 + digit
            }
            index += 1
        }
        return true
    }

    /// The kind a specifier with `conversion` and the length `modifier` before it reads; nil for a pair outside the
    /// safe list. A whole number takes no modifier, read in 32 bits, or one that reads 64: `l`, `ll`, `q`, `j`, `z` or
    /// `t`. A double takes none or `l`; text and a plural variable take none.
    private static func kind(of conversion: Unicode.Scalar, modifier: String, isVariable: Bool) -> Kind? {
        let isWide: Bool? = switch modifier {
        case "": false
        case "l", "ll", "q", "j", "z", "t": true
        default: nil
        }
        switch conversion {
        case "@":
            guard modifier.isEmpty else { return nil }
            return isVariable ? .variable : .object
        case "d", "i":
            return isWide.map { .wholeNumber(isWide: $0, isUnsigned: false) }
        case "u", "o", "x", "X":
            return isWide.map { .wholeNumber(isWide: $0, isUnsigned: true) }
        case "f", "F", "e", "E", "g", "G", "a", "A":
            return modifier.isEmpty || modifier == "l" ? .double : nil
        default:
            return nil
        }
    }

    /// `value` as the argument a specifier of `kind` reads; nil when it can't be one.
    static func convert(_ value: Value, to kind: Kind, locale: Locale) -> (any CVarArg)? {
        switch kind {
        case .wholeNumber(let isWide, let isUnsigned):
            // An unsigned specifier reads the same bits as its signed twin, so a number from 0 that the twin holds
            // prints the same either way.
            guard let whole = ValueCoercion.integer(of: value), !isUnsigned || whole >= 0 else { return nil }
            if isWide { return whole }
            return Int32(exactly: whole)
        case .variable:
            return ValueCoercion.integer(of: value)
        case .double:
            return ValueCoercion.double(of: value)
        case .object:
            return text(of: value, locale: locale).map { $0 as NSString }
        }
    }

    /// The text `%@` places for `value`: content as it is, when it holds to the content rules, and numbers, money,
    /// moments and durations formatted for `locale`; nil for a value that has no text, such as a list, or text that
    /// breaks the rules.
    static func text(of value: Value, locale: Locale) -> String? {
        switch value {
        case .string(let text):
            return ContentRules.isValidString(text) ? text : nil
        case .integer(let whole):
            return whole.formatted(.number.locale(locale))
        case .number(let number):
            return number.isFinite ? number.formatted(.number.locale(locale)) : nil
        case .decimal(let decimal):
            return decimal.formatted(.number.locale(locale))
        case .money(let amount, let code):
            return amount.formatted(.currency(code: code).locale(locale))
        case .date(let date):
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
        case .duration(let duration):
            return duration.formatted(
                .units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated).locale(locale)
            )
        case .null, .bool, .list, .record:
            return nil
        }
    }
}
