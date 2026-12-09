import Foundation
import Testing
@testable import NamusKitSettingsUI

// MARK: - What logs, and what doesn't

extension LogCoverageTests {
    @Test("Every category is the kit's, or a part of it")
    func categoriesAreTheKits() {
        for category in LogCoverage.categories.values.flatMap(\.self) {
            #expect(category.wholeMatch(of: /settings-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every logging type sets, in its sources, the category the table gives it")
    func everyCategoryIsTheOneItsSourcesSet() throws {
        for (file, categories) in LogCoverage.categories {
            let source = try PublicTypes.sourceText(ofFile: file)
            for category in categories {
                #expect(source.contains(".category = \"\(category)\""), "\(file) doesn't write under \(category)")
            }
        }
    }

    @Test("Only the logging types set a category; the parts they own write under their owner's")
    func onlyOwnersSetCategories() throws {
        for file in try PublicTypes.sourceFiles() where LogCoverage.categories[file] == nil {
            let source = try PublicTypes.sourceText(ofFile: file)
            #expect(source.contains(".category =") == false, "\(file) sets a category of its own")
        }
    }

    @Test("Atoms are value code, which doesn't log")
    func atomsDontLog() throws {
        for file in try PublicTypes.sourceFiles(level: "Atoms") {
            let source = try PublicTypes.sourceText(ofFile: file)
            let logs = source.contains(/\bLog\b|\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(!logs, "\(file) logs")
        }
    }

    @Test("Every molecule and organism logs, or is listed with the reason it doesn't")
    func everyFileIsAccountedFor() throws {
        let files = try PublicTypes.sourceFiles(level: "Molecules") + PublicTypes.sourceFiles(level: "Organisms")
        for file in files {
            let source = try PublicTypes.sourceText(ofFile: file)
            let logs = source.contains(/\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(logs != (LogCoverage.silentFiles[file] != nil), "\(file)")
        }
    }

    @Test("Every public type either logs or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared()
        let logging: Set = ["SettingsRegistry", "SettingsModel"]
        #expect(declared == logging.union(LogCoverage.silentTypes.keys))
    }
}

/// What this kit's logging covers: the files of the types that log, with the category each writes under; the parts
/// that write under their owner's; and the files and public types that don't log, each with its reason.
enum LogCoverage {
    /// The source files, relative to the kit's sources, of the types that log, and the categories each writes under.
    /// Their extensions write under the same.
    static let categories: [String: [String]] = [
        "Molecules/SettingsRegistry.swift": ["settings-ui.registry"],
        "Organisms/SettingsModel.swift": ["settings-ui"]
    ]

    /// The files that write under the category of the type that owns them, and why.
    static let ownersCategory: [String: String] = [
        "Organisms/ChangeBroadcast.swift": "The model's own change streams, made with the model's log.",
        "Organisms/SettingsModel+Actions.swift": "The model's actions, written through the model's log.",
        "Organisms/SettingsModel+Transfer.swift": "The model's export and import, written through the model's log."
    ]

    /// The molecules and organisms, by their files, that don't log, and why.
    static let silentFiles: [String: String] = [
        "Molecules/SearchIndex.swift": "Pure value code: matches folded words; the model logs folding and searches.",
        "Molecules/SearchText.swift": "Pure value code: folds words for matching; the model logs searches.",
        "Molecules/SettingsExport.swift": "Pure value code: a codec; the model logs exporting, importing and refusals."
    ]

    /// The entries no test drives, and why.
    static let undrivenEntries: [String: String] = [
        "Couldn't save": "A checked value is a finite number, a Boolean or text, which JSONEncoder always encodes."
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Setting": "A value and its checks: the model logs refusals and changes by the setting's key.",
        "SettingKey": "A value: the name of a setting, which the registry and model write as it is.",
        "SettingValue": "A value: the model writes it only for switches, numbers and options of settings not private.",
        "SettingOption": "A value: the model writes an option's ID, never its title.",
        "SettingCondition": "A value: the registry and model log conditions that never hold, and what shows.",
        "SettingActionRole": "A value: the model logs running the action, whatever its role.",
        "SettingsSection": "A value: the registry logs adding, replacing and leaving out, by section ID.",
        "SettingChange": "A value the model streams after logging the change.",
        "SettingsImportResult": "A value: the model logs the import's counts.",
        "SettingsError": "A value: the error the model throws, after logging the refusal."
    ]
}
