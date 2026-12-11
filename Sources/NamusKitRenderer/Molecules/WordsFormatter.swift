import Foundation
import NamusKitLanguage

/// Places a sentence's arguments in its format, holding every format specifier to the value it places.
///
/// A format comes from the app's String Catalog, but the renderer still treats it as untrusted: `String(format:)`
/// reads each argument as its specifier says, so a specifier that doesn't fit its value, or one that reads memory
/// (`%s`, `%p`, `%n`), would be a crash or worse. Each argument is converted to the kind its specifier reads, a
/// value that can't be is refused, and so is a format with a specifier outside the safe list, or one that names an
/// argument the words weren't given. Text placed by `%@` is shown as it is: content can't become a key or Markdown.
///
/// A plural variable (`%#@count@`) takes a whole number, which the catalog's plural rules choose the form by: its
/// inner format reads a whole number (`%lld`), so a fraction is refused rather than read as the wrong bits. `%c` is
/// refused too: it places any character a number names, a control or a bidi override among them.
enum WordsFormatter {
    /// The kinds of value a specifier reads.
    enum Kind: Equatable {
        /// `%@`: text.
        case object
        /// `%d`, `%lld` and the like: a whole number.
        case integer
        /// `%f`, `%g` and the like: a double.
        case double
        /// `%#@name@`: a plural variable, which takes the whole number it counts.
        case variable
    }

    /// The words: `format` with `arguments` placed, formatted for `locale`; nil when the format or an argument is
    /// refused, or the result is longer than `maximumLength` characters.
    static func format(
        _ format: String,
        arguments: [Value],
        locale: Locale,
        maximumLength: Int
    ) -> String? {
        guard let kinds = specifiers(in: format) else { return nil }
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
    /// list, a width or precision read from an argument, or one position read as two kinds.
    static func specifiers(in format: String) -> [Int: Kind]? {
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
            while index < scalars.count, scalars[index] == "." || ("0"..."9").contains(scalars[index]) {
                index += 1
            }
            guard index < scalars.count, scalars[index] != "*" else { return nil }
            // Length modifiers.
            while index < scalars.count, "hlqLzjt".unicodeScalars.contains(scalars[index]) {
                index += 1
            }
            guard index < scalars.count else { return nil }
            let kind: Kind
            switch scalars[index] {
            case "@": kind = isVariable ? .variable : .object
            case "d", "i", "o", "u", "x", "X": kind = .integer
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
        case .double:
            return ValueCoercion.double(of: value)
        case .object:
            return text(of: value, locale: locale).map { $0 as NSString }
        }
    }

    /// The text `%@` places for `value`: content as it is, and numbers, money, moments and durations formatted for
    /// `locale`; nil for a value that has no text, such as a list.
    static func text(of value: Value, locale: Locale) -> String? {
        switch value {
        case .string(let text):
            return text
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
