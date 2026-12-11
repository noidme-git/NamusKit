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
/// A whole number is read at the width its length modifier names: `%lld`, `%ld` and the like read 64 bits, and `%d`
/// with none, or `%hd`, reads 32, so a number that doesn't fit 32 bits is refused rather than printed wrongly. A field
/// width or a precision past the limit the renderer is given is refused before anything is formatted, so a format
/// can't make the formatter allocate a field of any size it names.
///
/// A plural variable (`%#@count@`) takes a whole number, which the catalog's plural rules choose the form by: its
/// inner format reads a whole number (`%lld`), so a fraction is refused rather than read as the wrong bits. `%c` is
/// refused too: it places any character a number names, a control or a bidi override among them.
enum WordsFormatter {
    /// The kinds of value a specifier reads.
    enum Kind: Equatable {
        /// `%@`: text.
        case object
        /// `%lld`, `%ld` and the like: a whole number in 64 bits.
        case integer
        /// `%d`, `%hd` and the like, with no length modifier or a short one: a whole number in 32 bits.
        case shortInteger
        /// `%f`, `%g` and the like: a double.
        case double
        /// `%#@name@`: a plural variable, which takes the whole number it counts.
        case variable
    }

    /// The words: `format` with `arguments` placed, formatted for `locale`; nil when the format or an argument is
    /// refused, or the result is longer than `maximumLength` characters.
    ///
    /// - Parameter maximumWidth: The widest field, and the most digits after the point, a specifier may ask for.
    static func format(
        _ format: String,
        arguments: [Value],
        locale: Locale,
        maximumLength: Int,
        maximumWidth: Int
    ) -> String? {
        guard let kinds = specifiers(in: format, maximumWidth: maximumWidth) else { return nil }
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
        var kinds: [Int: Kind] = [:]
        var next = 1
        let scalars = Array(format.unicodeScalars)
        var index = 0
        while index < scalars.count {
            guard scalars[index] == "%" else {
                index += 1
                continue
            }
            index += 1
            guard index < scalars.count else { return nil }
            if scalars[index] == "%" {
                index += 1
                continue
            }
            // An explicit position: digits followed by `$`.
            var position: Int?
            var lookahead = index
            var digits = 0
            while lookahead < scalars.count, lookahead - index < 3, ("0"..."9").contains(scalars[lookahead]) {
                digits = digits * 10 + Int(scalars[lookahead].value - 48)
                lookahead += 1
            }
            if lookahead > index, lookahead < scalars.count, scalars[lookahead] == "$" {
                guard digits > 0 else { return nil }
                position = digits
                index = lookahead + 1
            }
            var isVariable = false
            // Flags, width and precision; `*` reads an argument and is refused.
            while index < scalars.count, "-+ #0'".unicodeScalars.contains(scalars[index]) {
                if scalars[index] == "#" { isVariable = true }
                index += 1
            }
            // The width, then the precision: each a run of digits no larger than `maximumWidth`.
            var number = 0
            while index < scalars.count, scalars[index] == "." || ("0"..."9").contains(scalars[index]) {
                if scalars[index] == "." {
                    number = 0
                } else {
                    number = number * 10 + Int(scalars[index].value - 48)
                    guard number <= maximumWidth else { return nil }
                }
                index += 1
            }
            guard index < scalars.count, scalars[index] != "*" else { return nil }
            // Length modifiers: a whole number is 64 bits after any but `h`.
            var modifiers = ""
            while index < scalars.count, "hlqLzjt".unicodeScalars.contains(scalars[index]) {
                modifiers.unicodeScalars.append(scalars[index])
                index += 1
            }
            guard index < scalars.count else { return nil }
            let isWide = !modifiers.isEmpty && !modifiers.hasPrefix("h")
            let kind: Kind
            switch scalars[index] {
            case "@": kind = isVariable ? .variable : .object
            case "d", "i", "o", "u", "x", "X": kind = isWide ? .integer : .shortInteger
            case "f", "F", "e", "E", "g", "G", "a", "A": kind = .double
            default: return nil
            }
            index += 1
            let place = position ?? next
            if position == nil { next += 1 }
            if let earlier = kinds[place], earlier != kind { return nil }
            kinds[place] = kind
        }
        return kinds
    }

    /// `value` as the argument a specifier of `kind` reads; nil when it can't be one.
    static func convert(_ value: Value, to kind: Kind, locale: Locale) -> (any CVarArg)? {
        switch kind {
        case .integer, .variable:
            return ValueCoercion.integer(of: value)
        case .shortInteger:
            return ValueCoercion.integer(of: value).flatMap { Int32(exactly: $0) }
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
