import Foundation

extension ListingSchema {
    /// The attributes that apply to `content`, in the schema's order: those whose condition holds for the values that
    /// count, so a value left from an attribute that no longer applies makes no other apply.
    public func applicableAttributes(for content: ListingContent) -> [ListingAttribute] {
        let values = settledValues(content.attributes)
        return attributes.filter { $0.applies(to: values) }
    }

    /// The problems `content` has against the schema, at most one a field, in a fixed order: title, details, the
    /// attributes that apply in the schema's order, price, photos, then locality.
    ///
    /// An attribute that doesn't apply isn't checked, and a value for it isn't a problem: ``fitted(_:)`` drops it, so
    /// switching back and forth while editing loses nothing. Options loaded from the backend are the backend's to
    /// check; the kit checks only how many are chosen.
    ///
    /// - Parameters:
    ///   - content: The listing's content.
    ///   - today: The day it's checked on, as a year, a month and a day in the Gregorian calendar, which the rules
    ///     for dates count from.
    public func problems(in content: ListingContent, today: DateComponents) -> [ListingProblem] {
        let values = settledValues(content.attributes)
        var problems: [ListingProblem] = []
        func add(_ field: ListingField, _ kind: ListingProblem.Kind?) {
            if let kind {
                problems.append(ListingProblem(field, kind))
            }
        }
        add(.title, title.problem(with: content.title))
        add(.details, details.problem(with: content.details))
        for attribute in attributes where attribute.applies(to: values) {
            let value = content.attributes[attribute.key]
            add(.attribute(attribute.key), attribute.problem(with: value, given: values, today: today))
        }
        add(.price, priceProblem(with: content.pricing))
        add(.photos, Check.count(content.photos.count, within: photos))
        add(.locality, requiresLocality && Check.isBlank(content.locality?.name ?? "") ? .missing : nil)
        return problems
    }

    /// The problems of changing a live listing's content from `old` to `new`: ``ListingProblem/Kind/fixed`` for each
    /// attribute fixed once live whose value would be given, taken away or changed, in the schema's order.
    ///
    /// The values compared are those ``fitted(_:)`` keeps, the ones the backend holds.
    public func problems(changing old: ListingContent, to new: ListingContent) -> [ListingProblem] {
        let before = settledValues(old.attributes)
        let after = settledValues(new.attributes)
        return attributes
            .filter { $0.isFixedOnceLive && before[$0.key] != after[$0.key] }
            .map { ListingProblem(.attribute($0.key), .fixed) }
    }

    /// `content` with only the attribute values that count: without values for attributes the schema doesn't have or
    /// that don't apply, and without options no longer offered, dropping a choice left with none.
    ///
    /// A listing's content is fitted before it's sent, so the values kept while editing never reach the backend.
    public func fitted(_ content: ListingContent) -> ListingContent {
        var fitted = content
        fitted.attributes = settledValues(content.attributes)
        return fitted
    }

    /// The values among `values` that count: those of attributes that apply, with only the options offered, worked
    /// out again until nothing more drops, so a value only counts when the values it depends on count too.
    func settledValues(_ values: [ListingAttribute.Key: AttributeValue]) -> [ListingAttribute.Key: AttributeValue] {
        var settled = values
        while true {
            // Each round keeps a part of the last round's values, so the rounds end.
            var next: [ListingAttribute.Key: AttributeValue] = [:]
            for attribute in attributes where attribute.applies(to: settled) {
                guard let value = settled[attribute.key] else { continue }
                next[attribute.key] = attribute.keepingOffered(value, given: settled)
            }
            if next == settled {
                return settled
            }
            settled = next
        }
    }

    /// The problem with `pricing` under the schema's rule for prices, if any.
    private func priceProblem(with pricing: Listing.Pricing?) -> ListingProblem.Kind? {
        guard let rule = price else { return pricing == nil ? nil : .notApplicable }
        guard let pricing else { return rule.isRequired ? .missing : nil }
        let isRangeRefused = pricing.upperAmount != nil && rule.allowsRange == false
        let isNegotiableRefused = pricing.isNegotiable && rule.allowsNegotiable == false
        let isPeriodRefused = pricing.period != nil && rule.periods.isEmpty
        if isRangeRefused || isNegotiableRefused || isPeriodRefused {
            return .notApplicable
        }
        if let problem = Check.amount(pricing.amount, within: rule.bounds) {
            return problem
        }
        if let upperAmount = pricing.upperAmount {
            if upperAmount < pricing.amount {
                return .belowMinimum(pricing.amount)
            }
            if let problem = Check.value(upperAmount, within: rule.bounds) {
                return problem
            }
        }
        guard rule.periods.isEmpty == false else { return nil }
        guard let period = pricing.period else { return .missing }
        return rule.periods.contains(period) ? nil : .notAnOption
    }
}

extension ListingSchema.TextRule {
    /// The problem with `text` under the rule, if any: missing when blank and the fewest is at least one, too short
    /// when trimmed below the fewest, too long as written past the most.
    fileprivate func problem(with text: String) -> ListingProblem.Kind? {
        let trimmedCount = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        if trimmedCount == 0 && length.lowerBound >= 1 {
            return .missing
        }
        if trimmedCount < length.lowerBound {
            return .tooShort(minimum: length.lowerBound)
        }
        if text.count > length.upperBound {
            return .tooLong(maximum: length.upperBound)
        }
        return nil
    }
}

extension ListingAttribute {
    /// The problem with `value` for this attribute, if any, given the values that count and the day it's checked on.
    fileprivate func problem(
        with value: AttributeValue?,
        given values: [Key: AttributeValue],
        today: DateComponents
    ) -> ListingProblem.Kind? {
        guard let value else { return isRequired ? .missing : nil }
        switch (kind, value) {
        case (.text(let length, _), .text(let text)):
            if Check.isBlank(text) {
                return isRequired ? .missing : nil
            }
            return ListingSchema.TextRule(length: length).problem(with: text)
        case (.number(let bounds, let step, _), .number(let number)):
            return Check.value(number, within: bounds) ?? Check.step(number, step, from: bounds?.lowerBound ?? 0)
        case (.money(let bounds, _), .money(let amount, _)):
            return Check.amount(amount, within: bounds)
        case (.choice(let choice), .choice(let chosen)):
            if chosen.isEmpty {
                return isRequired ? .missing : nil
            }
            return problem(with: chosen, in: choice, given: values)
        case (.flag, .flag):
            return nil
        case (.date(let days), .date(let components)):
            return Check.day(components, within: days, of: today)
        default:
            return .wrongKind
        }
    }

    /// `value` without the options this attribute doesn't offer for `values`, nil when none is left; a value for
    /// any other kind of attribute as it is.
    fileprivate func keepingOffered(_ value: AttributeValue, given values: [Key: AttributeValue]) -> AttributeValue? {
        guard case .choice(let choice) = kind, case .listed = choice.options, case .choice(let chosen) = value else {
            return value
        }
        let kept = chosen.intersection(offeredOptions(given: values).lazy.map(\.id))
        return kept.isEmpty ? nil : .choice(kept)
    }

    /// The problem with the options `chosen` for `choice`, if any: one not offered for `values`, or too few or too
    /// many chosen.
    private func problem(
        with chosen: Set<String>,
        in choice: Choice,
        given values: [Key: AttributeValue]
    ) -> ListingProblem.Kind? {
        if case .listed = choice.options, chosen.isSubset(of: offeredOptions(given: values).lazy.map(\.id)) == false {
            return .notAnOption
        }
        guard choice.allowsMultiple else { return chosen.count > 1 ? .tooManyChosen(maximum: 1) : nil }
        return choice.chosenCount.flatMap { Check.count(chosen.count, within: $0) }
    }
}

/// The checks the schema's rules share.
private enum Check {
    /// The Gregorian calendar in UTC, in which days are counted.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Whether `text` is empty once spaces and line breaks at its ends are trimmed.
    static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The problem with `value` outside `bounds`, if any; none without bounds.
    static func value(_ value: Decimal, within bounds: ClosedRange<Decimal>?) -> ListingProblem.Kind? {
        guard let bounds else { return nil }
        if value < bounds.lowerBound {
            return .belowMinimum(bounds.lowerBound)
        }
        return value > bounds.upperBound ? .aboveMaximum(bounds.upperBound) : nil
    }

    /// The problem with an amount of money, if any: below zero, or outside `bounds`.
    static func amount(_ amount: Decimal, within bounds: ClosedRange<Decimal>?) -> ListingProblem.Kind? {
        amount < 0 ? .belowMinimum(0) : value(amount, within: bounds)
    }

    /// The problem with `value` that isn't a whole number of `step`s from `base`, if any; none for no step, or one
    /// that isn't above zero.
    static func step(_ value: Decimal, _ step: Decimal?, from base: Decimal) -> ListingProblem.Kind? {
        guard let step, step > 0 else { return nil }
        var steps = (value - base) / step
        var wholeSteps = Decimal()
        NSDecimalRound(&wholeSteps, &steps, 0, .plain)
        return wholeSteps == steps ? nil : .notOnStep(step)
    }

    /// The problem with `count` chosen outside `bounds`, if any.
    static func count(_ count: Int, within bounds: ClosedRange<Int>) -> ListingProblem.Kind? {
        if count < bounds.lowerBound {
            return .tooFewChosen(minimum: bounds.lowerBound)
        }
        return count > bounds.upperBound ? .tooManyChosen(maximum: bounds.upperBound) : nil
    }

    /// The problem with the day `components` name, if any: none named, or one outside `days` from `today`.
    static func day(
        _ components: DateComponents,
        within days: ClosedRange<Int>?,
        of today: DateComponents
    ) -> ListingProblem.Kind? {
        guard let day = date(of: components) else { return .wrongKind }
        guard let days,
              let today = date(of: today),
              let offset = calendar.dateComponents([.day], from: today, to: day).day
        else { return nil }
        if offset < days.lowerBound {
            return .tooEarly
        }
        return offset > days.upperBound ? .tooLate : nil
    }

    /// The start of the day `components` name by their year, month and day; nil when they name none.
    static func date(of components: DateComponents) -> Date? {
        guard let year = components.year, let month = components.month, let day = components.day else { return nil }
        let named = DateComponents(year: year, month: month, day: day)
        return named.isValidDate(in: calendar) ? calendar.date(from: named) : nil
    }
}
