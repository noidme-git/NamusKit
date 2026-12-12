import Foundation

extension Linker {
    // MARK: Words

    /// Checks words: the key is in the catalog, with as many arguments as its format places, each one a value a
    /// format can show.
    mutating func checkWords(_ text: LocalizedText, in context: FormulaContext, file: String, at pointer: JSONPointer) {
        usedKeys.insert(text.key.rawValue)
        if let catalog {
            if let entry = catalog.entries[text.key.rawValue] {
                if entry.argumentCount != text.arguments.count {
                    report(
                        .argumentCountMismatch,
                        file: file,
                        at: pointer.appending("args"),
                        """
                        The words \(text.key) take \(entry.argumentCount) argument(s); \(text.arguments.count) are \
                        given.
                        """
                    )
                }
            } else {
                report(
                    .unknownStringKey,
                    file: file,
                    at: pointer.appending("string"),
                    "The String Catalog has no key \(text.key). Add it with its words in every locale.",
                    naming: text.key.rawValue,
                    among: catalog.entries.keys
                )
            }
        }
        for (index, argument) in text.arguments.enumerated() {
            let argumentPointer = pointer.appending("args").appending(index)
            switch argument {
            case .literal(.list), .literal(.null):
                report(
                    .typeMismatch,
                    file: file,
                    at: argumentPointer,
                    "An argument to words is one value: a number, text, a date or money."
                )
            case .literal:
                break
            case .formula(let formula):
                guard let value = check(formula, in: context, file: file, at: argumentPointer) else { continue }
                if value.type.isOptional {
                    report(
                        .optionalNotProven,
                        file: file,
                        at: argumentPointer.appending("="),
                        "Words need every argument; this one may be missing. Check it first, or use '??'."
                    )
                } else if !Self.isShowable(value.type) {
                    report(
                        .typeMismatch,
                        file: file,
                        at: argumentPointer.appending("="),
                        "An argument to words is one value: a number, text, a date or money, not \(value.type)."
                    )
                }
            }
        }
    }

    /// Whether a format can show a value of `type` as one argument.
    static func isShowable(_ type: CheckedType) -> Bool {
        switch type {
        case .bool, .integer, .number, .decimal, .string, .id, .date, .duration, .money, .integerLiteral,
             .numberLiteral, .stringLiteral, .enumeration, .any: true
        default: false
        }
    }

    mutating func chooseCatalog() {
        let name = manifest.value.strings.table + ".xcstrings"
        for path in project.catalogs.keys.sorted() {
            if path == name {
                catalog = project.catalogs[path]
                catalogPath = path
            } else {
                report(
                    .unexpectedFile,
                    .warning,
                    file: path,
                    at: .root,
                    "The manifest's strings table is \(manifest.value.strings.table), so this catalog is never read."
                )
            }
        }
    }

    mutating func checkStrings() {
        let table = manifest.value.strings
        guard let catalog, let catalogPath else {
            if !usedKeys.isEmpty {
                report(
                    .missingStringCatalog,
                    file: manifest.path,
                    at: JSONPointer.root.appending("strings").appending("table"),
                    "The project uses words but has no \(table.table).xcstrings."
                )
            }
            return
        }
        for key in usedKeys.sorted() {
            guard let entry = catalog.entries[key] else { continue }
            let missing = table.locales.filter { !entry.locales.contains($0) }
            if !missing.isEmpty {
                report(
                    .missingLocalization,
                    file: catalogPath,
                    at: JSONPointer.root.appending("strings").appending(key),
                    "The words have no translation for: \(missing.joined(separator: ", "))."
                )
            }
        }
        for key in catalog.entries.keys.sorted() where !usedKeys.contains(key) {
            report(
                .unusedString,
                .warning,
                file: catalogPath,
                at: JSONPointer.root.appending("strings").appending(key),
                "Nothing uses these words. Remove them, or use them."
            )
        }
    }

    // MARK: Capabilities

    /// Notes that a capability is used, reporting it when the manifest doesn't declare it.
    mutating func useCapability(_ name: QualifiedName, file: String, at pointer: JSONPointer) {
        usedCapabilities.insert(name)
        if !manifest.value.capabilities.contains(name) {
            report(
                .capabilityNotDeclared,
                file: file,
                at: pointer,
                """
                The manifest doesn't declare \(name). Add it to capabilities, so the app's reach is listed in one \
                place.
                """
            )
        }
    }

    mutating func checkCapabilitiesUsed() {
        for (index, name) in manifest.value.capabilities.enumerated() where !usedCapabilities.contains(name) {
            report(
                .capabilityUnused,
                .warning,
                file: manifest.path,
                at: JSONPointer.root.appending("capabilities").appending(index),
                "Nothing uses \(name). Remove it, so the app declares only what it does."
            )
        }
    }
}
