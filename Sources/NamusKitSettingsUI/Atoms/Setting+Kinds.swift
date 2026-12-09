import Foundation

extension Setting {
    /// A switch, off or on.
    ///
    /// - Parameters:
    ///   - key: The name it's stored under.
    ///   - title: What the person reads.
    ///   - defaultValue: Whether it's on until the person changes it.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    ///   - isPrivate: Whether it's never exported and its value never logged.
    public static func toggle(
        _ key: SettingKey,
        title: LocalizedStringResource,
        default defaultValue: Bool,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        isPrivate: Bool = false
    ) -> Setting {
        Setting(
            key, title: title, kind: .toggle(default: defaultValue), subtitle: subtitle, systemImage: systemImage,
            keywords: keywords, shownWhen: shownWhen, isPrivate: isPrivate
        )
    }

    /// One of a fixed list of options, stored as the chosen option's ID.
    ///
    /// - Parameters:
    ///   - key: The name it's stored under.
    ///   - title: What the person reads.
    ///   - options: What the person picks from, in the order shown. Their IDs are unique.
    ///   - defaultValue: The ID of the option chosen until the person changes it; one of `options`.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for. The options' titles are searched too.
    ///   - shownWhen: When it's shown; always by default.
    ///   - isPrivate: Whether it's never exported and its value never logged.
    public static func choice(
        _ key: SettingKey,
        title: LocalizedStringResource,
        options: [SettingOption],
        default defaultValue: String,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        isPrivate: Bool = false
    ) -> Setting {
        Setting(
            key, title: title, kind: .choice(options: options, default: defaultValue), subtitle: subtitle,
            systemImage: systemImage, keywords: keywords, shownWhen: shownWhen, isPrivate: isPrivate
        )
    }

    /// A number in a range, such as a volume or a quality.
    ///
    /// ```swift
    /// Setting.number("media.quality", title: "Photo quality", in: 0.5...1, step: 0.1, default: 0.8, format: .percent)
    /// ```
    ///
    /// - Parameters:
    ///   - key: The name it's stored under.
    ///   - title: What the person reads.
    ///   - range: The values allowed.
    ///   - step: When given, values are rounded to a multiple of it from the range's lower bound; it's more than 0.
    ///   - defaultValue: The number until the person changes it; in `range`.
    ///   - format: How a screen writes the number, such as `.percent` for 0.8 as "80%"; as a plain number in the
    ///     person's language by default.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    ///   - isPrivate: Whether it's never exported. A number is never logged, private or not.
    public static func number<Format: FormatStyle & Sendable>(
        _ key: SettingKey,
        title: LocalizedStringResource,
        in range: ClosedRange<Double>,
        step: Double? = nil,
        default defaultValue: Double,
        format: Format = FloatingPointFormatStyle<Double>(),
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        isPrivate: Bool = false
    ) -> Setting where Format.FormatInput == Double, Format.FormatOutput == String {
        Setting(
            key, title: title, kind: .number(range: range, step: step, default: defaultValue, format: format),
            subtitle: subtitle, systemImage: systemImage, keywords: keywords, shownWhen: shownWhen,
            isPrivate: isPrivate
        )
    }

    /// One line of text, such as a status.
    ///
    /// - Parameters:
    ///   - key: The name it's stored under.
    ///   - title: What the person reads.
    ///   - defaultValue: The text until the person changes it.
    ///   - maximumLength: The most characters allowed; no limit by default.
    ///   - allowsEmpty: Whether the text may be empty; it may by default.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    ///   - isPrivate: Whether it's never exported. Text is never logged, private or not.
    public static func text(
        _ key: SettingKey,
        title: LocalizedStringResource,
        default defaultValue: String,
        maximumLength: Int? = nil,
        allowsEmpty: Bool = true,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        isPrivate: Bool = false
    ) -> Setting {
        Setting(
            key, title: title,
            kind: .text(default: defaultValue, maximumLength: maximumLength, allowsEmpty: allowsEmpty),
            subtitle: subtitle, systemImage: systemImage, keywords: keywords, shownWhen: shownWhen, isPrivate: isPrivate
        )
    }

    /// A link to open, such as a help page or the app's licences.
    ///
    /// - Parameters:
    ///   - key: The name that identifies it.
    ///   - title: What the person reads.
    ///   - url: Where it goes.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    public static func link(
        _ key: SettingKey,
        title: LocalizedStringResource,
        url: URL,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil
    ) -> Setting {
        Setting(
            key, title: title, kind: .link(url), subtitle: subtitle, systemImage: systemImage, keywords: keywords,
            shownWhen: shownWhen
        )
    }

    /// Something to do now, such as clearing a cache, which the settings model runs.
    ///
    /// - Parameters:
    ///   - key: The name that identifies it.
    ///   - title: What the person reads.
    ///   - role: Whether it can be undone; a screen asks first for a destructive one. Standard by default.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    ///   - perform: What it does. It may throw; the model logs the failure and passes it on.
    public static func action(
        _ key: SettingKey,
        title: LocalizedStringResource,
        role: SettingActionRole = .standard,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil,
        perform: @escaping @Sendable () async throws -> Void
    ) -> Setting {
        Setting(
            key, title: title, kind: .action(role: role, perform: perform), subtitle: subtitle,
            systemImage: systemImage, keywords: keywords, shownWhen: shownWhen
        )
    }

    /// A value to read, such as a version number: `.info("about.version", title: "Version", value: "\(version)")`.
    ///
    /// A value that changes while the app runs, such as the storage used, belongs in a row of the app's own.
    ///
    /// - Parameters:
    ///   - key: The name that identifies it.
    ///   - title: What the person reads.
    ///   - value: What's shown beside the title, in the person's language.
    ///   - subtitle: More words under the title; none by default.
    ///   - systemImage: An SF Symbol beside the title; none by default.
    ///   - keywords: Other words a person might search for.
    ///   - shownWhen: When it's shown; always by default.
    public static func info(
        _ key: SettingKey,
        title: LocalizedStringResource,
        value: LocalizedStringResource,
        subtitle: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        keywords: [LocalizedStringResource] = [],
        shownWhen: SettingCondition? = nil
    ) -> Setting {
        Setting(
            key, title: title, kind: .info(value), subtitle: subtitle, systemImage: systemImage, keywords: keywords,
            shownWhen: shownWhen
        )
    }
}
