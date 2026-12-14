import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitUI

/// A text outline of what a screen draws now: each node the renderer resolves, with its properties, modifiers and
/// accessibility, in the order it draws them.
///
/// It walks the same resolution the renderer's views draw from, so a golden of the outline pins what a definition
/// means on screen without depending on pixels: a property that loses its value, a fallback, a row dropped or an `if`
/// that flips shows as a changed line. Tests and tools use it; an app never links it.
///
/// ```swift
/// let tree = RenderTree(app: app, configuration: RendererConfiguration(strings: strings, data: sampleData))
/// let outline = await tree.outline(of: "home")
/// ```
@MainActor
public struct RenderTree {
    /// What an outline is drawn under: the environment formulas read, and the theme family its first line names.
    public struct Settings: Hashable, Sendable {
        /// The theme family the outline names; nil for the theme the app wears.
        public var family: Theme.Family?
        /// What formulas read as `env.layoutDirection`: `leftToRight` or `rightToLeft`.
        public var layoutDirection: String
        /// What formulas read as `env.colorScheme`: `light` or `dark`.
        public var colorScheme: String
        /// What formulas read as `env.dynamicTypeSize`, such as `large` or `accessibility5`.
        public var dynamicTypeSize: String
        /// What formulas read as `env.isAccessibilitySize`: whether text is at an accessibility size.
        public var isAccessibilitySize: Bool
        /// What formulas read as `env.locale`, such as `en`.
        public var locale: String

        /// The settings given, and otherwise English, left to right, light and the default text size, in the theme the
        /// app wears.
        public init(
            family: Theme.Family? = nil,
            layoutDirection: String = "leftToRight",
            colorScheme: String = "light",
            dynamicTypeSize: String = "large",
            isAccessibilitySize: Bool = false,
            locale: String = "en"
        ) {
            self.family = family
            self.layoutDirection = layoutDirection
            self.colorScheme = colorScheme
            self.dynamicTypeSize = dynamicTypeSize
            self.isAccessibilitySize = isAccessibilitySize
            self.locale = locale
        }
    }

    /// The run whose screens are outlined.
    package let runtime: AppRuntime

    /// Outlines of `app` as a host runs it with `configuration`: the words come from the configuration's strings, and
    /// each source's data from its data loader.
    public init(app: ValidatedApp, configuration: RendererConfiguration) {
        runtime = HostedApp(app: app, configuration: configuration).runtime(for: app)
        runtime.start()
    }

    /// Outlines of what `runtime` draws, for the tests in this package that drive a run of their own.
    package init(runtime: AppRuntime) {
        self.runtime = runtime
    }

    /// The outline of `screen` with `arguments`, under `settings`, once its sources first reported.
    ///
    /// - Parameters:
    ///   - screen: One of the app's screens. A screen the app doesn't have is outlined as the fallback drawn for it.
    ///   - arguments: The screen's parameters.
    ///   - sensitiveArguments: The parameters given a sensitive value, which the outline marks `private` where drawn.
    ///   - settings: What the environment holds while the screen is outlined.
    public func outline(
        of screen: Identifier,
        arguments: [Identifier: Value] = [:],
        sensitiveArguments: Set<Identifier> = [],
        settings: Settings = Settings()
    ) async -> String {
        apply(settings)
        let instance = ScreenInstance(screen: screen, arguments: arguments, sensitiveArguments: sensitiveArguments)
        guard let definition = runtime.app.screens[screen], let session = runtime.prepare(instance) else {
            return header(settings) + "\nfallback(\(FallbackReason.screenUnavailable.kind)) /screens/\(screen)\n"
        }
        await session.settled()
        let context = ScreenContext(runtime: runtime, session: session)
        var lines = [header(settings)]
        if let title = definition.title.flatMap({ context.text($0, locals: LocalScope()) }) {
            lines.append("title \(Self.quoted(title))")
        }
        for (index, entry) in definition.toolbar.enumerated() {
            lines.append("toolbar \(entry.placement.rawValue):")
            walk(entry.item, at: JSONPointer(tokens: ["toolbar", String(index), "item"]), locals: LocalScope(),
                 context: context, depth: 1, into: &lines)
        }
        lines.append("body:")
        walk(definition.body, at: JSONPointer(tokens: ["body"]), locals: LocalScope(), context: context, depth: 1,
             into: &lines)
        if let bar = definition.bottomBar {
            lines.append("bottomBar:")
            walk(bar, at: JSONPointer(tokens: ["bottomBar"]), locals: LocalScope(), context: context, depth: 1,
                 into: &lines)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func apply(_ settings: Settings) {
        let environment = runtime.environment
        environment.layoutDirection = settings.layoutDirection
        environment.colorScheme = settings.colorScheme
        environment.dynamicTypeSize = settings.dynamicTypeSize
        environment.isAccessibilitySize = settings.isAccessibilitySize
        environment.locale = settings.locale
    }

    private func header(_ settings: Settings) -> String {
        let family = settings.family.map(\.rawValue) ?? runtime.themeID.rawValue
        return "theme=\(family) direction=\(settings.layoutDirection) scheme=\(settings.colorScheme) "
            + "type=\(settings.dynamicTypeSize) locale=\(settings.locale)"
    }

    // MARK: Walking

    private func walk(
        _ node: Node,
        at path: JSONPointer,
        locals: LocalScope,
        context: ScreenContext,
        depth: Int,
        into lines: inout [String]
    ) {
        let indent = String(repeating: "  ", count: depth)
        switch context.resolve(node, at: path, locals: locals) {
        case .hidden:
            return
        case .fallback(let reason, let fallback):
            lines += fallbackLines((reason, fallback), at: path, locals: locals, context: context, depth: depth)
        case .component(let resolved, let modifiers):
            lines.append(indent + Self.describe(resolved, modifiers))
            contents(of: resolved, context: context, depth: depth + 1, into: &lines)
        }
    }

    /// The lines of a node's fallback, as the renderer draws it: the node's own, or the neutral placeholder.
    private func fallbackLines(
        _ fallback: (reason: FallbackReason, node: Node?),
        at path: JSONPointer,
        locals: LocalScope,
        context: ScreenContext,
        depth: Int
    ) -> [String] {
        let indent = String(repeating: "  ", count: depth)
        var lines = [indent + "fallback(\(fallback.reason.kind)) \(path)"]
        if let node = fallback.node {
            walk(node, at: path.appending("fallback"), locals: locals, context: context, depth: depth + 1, into: &lines)
        } else {
            lines.append(indent + "  ImagePlaceholder reason=failed label=\(Self.quoted("Couldn't show this"))")
        }
        return lines
    }

    /// The lines of a `ForEach`'s rows, or of its fallback when it dropped every item, as the renderer draws them.
    private func forEachLines(of node: ResolvedNode, context: ScreenContext, depth: Int) -> [String] {
        let indent = String(repeating: "  ", count: depth)
        guard let content = node.node.slots["content"] else { return [] }
        let result = context.forEachContent(of: node)
        var lines = result.dropped > 0 ? [indent + "dropped \(result.dropped)"] : []
        switch result {
        case .fallback:
            let fallback = (FallbackReason.propertyUnavailable("key"), node.node.fallback)
            lines += fallbackLines(fallback, at: node.path, locals: node.locals, context: context, depth: depth)
        case .rows(let rows, _):
            for row in rows {
                lines.append(indent + "row")
                walk(content, at: node.path.appending("slots").appending("content"), locals: row.locals,
                     context: context, depth: depth + 1, into: &lines)
            }
        }
        return lines
    }

    private func contents(of node: ResolvedNode, context: ScreenContext, depth: Int, into lines: inout [String]) {
        let indent = String(repeating: "  ", count: depth)
        switch node.type {
        case .forEach:
            lines += forEachLines(of: node, context: context, depth: depth)
        case .dataPhase:
            guard let source = context.source(of: node.node) else {
                lines.append(indent + "fallback(\(FallbackReason.propertyUnavailable("data").kind)) \(node.path)")
                return
            }
            let phase = source.cell.state.phase
            lines.append(indent + "phase=\(phase.rawValue)")
            let order: [Identifier] = switch phase {
            case .loading: ["loading"]
            case .loaded: ["loaded"]
            case .empty: ["empty", "loaded"]
            case .failed: ["failed"]
            }
            if let name = order.first(where: { node.node.slots[$0] != nil }), let slot = node.node.slots[name] {
                walk(slot, at: node.path.appending("slots").appending(name.rawValue), locals: node.locals,
                     context: context, depth: depth, into: &lines)
            } else if phase == .loading {
                lines.append(indent + "ProgressView")
            } else if phase == .failed {
                lines.append(indent + "EmptyState title=\(Self.quoted("That didn't work")) retry")
            }
        case .fragment:
            switch context.fragment(of: node.node, locals: node.locals) {
            case .fragment(let fragment, let scope):
                walk(fragment.body, at: node.path.appending("fragment"), locals: scope, context: context,
                     depth: depth, into: &lines)
            case .unavailable(let reason):
                lines.append(indent + "fallback(\(reason.kind)) \(node.path)")
            }
        default:
            for name in node.node.slots.keys.sorted() {
                guard let slot = node.node.slots[name] else { continue }
                lines.append(indent + "slot \(name):")
                walk(slot, at: node.path.appending("slots").appending(name.rawValue), locals: node.locals,
                     context: context, depth: depth + 1, into: &lines)
            }
            for (index, child) in node.node.children.enumerated() {
                walk(child, at: node.path.appending("children").appending(index), locals: node.locals,
                     context: context, depth: depth, into: &lines)
            }
        }
    }

    // MARK: Describing

    /// One node's line: its type, its properties, its modifiers and its accessibility.
    package static func describe(_ node: ResolvedNode, _ modifiers: ResolvedModifiers) -> String {
        var parts = [node.type.rawValue]
        for name in node.properties.names {
            guard let entry = node.properties.entries[name] else { continue }
            let text: String = switch entry {
            case .text(let words): quoted(words)
            case .binding(let path, let value): "@\(path)=\(describe(value))"
            case .value(.list(let items)) where node.type == .forEach: "list(\(items.count))"
            case .value(let value): describe(value)
            }
            parts.append("\(name)=\(text)")
        }
        parts.append(contentsOf: describe(modifiers))
        return parts.joined(separator: " ")
    }

    private static func describe(_ modifiers: ResolvedModifiers) -> [String] {
        var parts: [String] = []
        switch modifiers.padding {
        case .all(let spacing)?: parts.append("padding=\(spacing.rawValue)")
        case .edges(let edges, let spacing)?:
            parts.append("padding=\(edges.map(\.rawValue).sorted().joined(separator: ",")):\(spacing.rawValue)")
        case nil: break
        }
        if let frame = modifiers.frame {
            parts.append("frame=\(frame.width?.rawValue ?? "-")x\(frame.height?.rawValue ?? "-")"
                + (frame.alignment.map { "@\($0.rawValue)" } ?? ""))
        }
        if let surface = modifiers.surface { parts.append("surface=\(surface)") }
        if let scrim = modifiers.scrim { parts.append("scrim=\(scrim.rawValue)") }
        if modifiers.isDisabled { parts.append("disabled") }
        if modifiers.isConcealed { parts.append("concealed") }
        if modifiers.isSkeleton { parts.append("skeleton") }
        if modifiers.isPrivacySensitive { parts.append("private") }
        if let label = modifiers.label { parts.append("a11y.label=\(quoted(label))") }
        if let hint = modifiers.hint { parts.append("a11y.hint=\(quoted(hint))") }
        if let value = modifiers.value { parts.append("a11y.value=\(quoted(value))") }
        if modifiers.isHidden { parts.append("a11y.hidden") }
        if modifiers.isHeader { parts.append("a11y.header") }
        if modifiers.combinesChildren { parts.append("a11y.combine") }
        if let priority = modifiers.sortPriority { parts.append("a11y.sort=\(priority)") }
        for name in modifiers.actionNames { parts.append("a11y.action=\(quoted(name))") }
        return parts
    }

    /// A value as one line of text.
    private static func describe(_ value: Value) -> String {
        switch value {
        case .null: "null"
        case .bool(let flag): String(flag)
        case .integer(let whole): String(whole)
        case .number(let number): String(number)
        case .decimal(let decimal): "\(decimal)"
        case .string(let text): quoted(text)
        case .date(let date): date.formatted(.iso8601)
        case .duration(let duration): "\(duration.components.seconds)s"
        case .money(let amount, let currencyCode): "\(amount) \(currencyCode)"
        case .list(let items): "[" + items.map(describe).joined(separator: ", ") + "]"
        case .record(let fields):
            "{" + fields.keys.sorted().map { "\($0): \(describe(fields[$0] ?? .null))" }.joined(separator: ", ") + "}"
        }
    }

    /// `text` in quotes, with quotes, backslashes and line breaks escaped.
    private static func quoted(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }
}
