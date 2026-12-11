import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// The standard controls: text, buttons, toggles, steppers, text fields, pickers, progress and gauges.
///
/// A control that writes state writes through its binding, which holds each write to the state's declaration; its
/// `change` event runs after a write is kept.
struct ControlComponentView: View {
    let component: StandardComponent
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        let properties = node.properties
        switch component {
        case .text:
            Text(properties.text("text") ?? "")
                .textRole(StandardValues.textRole(properties.string("role")))
        case .button:
            button
        case .toggle:
            if let isOn = Bindings.bool(properties.binding("isOn")) {
                let toggle = Toggle(properties.text("title") ?? "", isOn: isOn)
                if properties.string("style") == "chip" {
                    toggle.toggleStyle(.chip)
                } else {
                    toggle.toggleStyle(.switch)
                }
            }
        case .stepper:
            if let value = Bindings.integer(properties.binding("value")) {
                let minimum = properties.integer("minimum") ?? Int.min
                let maximum = max(properties.integer("maximum") ?? Int.max, minimum)
                Stepper(
                    properties.text("label") ?? "",
                    value: value,
                    in: minimum...maximum,
                    step: max(properties.integer("step") ?? 1, 1)
                )
            }
        case .textField:
            textField
        case .picker:
            picker
        case .progressView:
            progress
        case .gauge:
            gauge
        default:
            EmptyView()
        }
    }

    // MARK: Button

    @ViewBuilder private var button: some View {
        let properties = node.properties
        let title = properties.text("title") ?? ""
        let tone = StandardValues.tone(properties.string("tone")) ?? .accent
        let base = Button(role: StandardValues.buttonRole(properties.string("role"))) {
            node.perform("tap")
        } label: {
            if node.node.children.isEmpty {
                Text(title)
            } else {
                node.childrenView(in: context)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(title))
            }
        }
        switch properties.string("style") {
        case "primary": base.buttonStyle(PrimaryButtonStyle(tone: tone))
        case "secondary": base.buttonStyle(SecondaryButtonStyle(tone: tone))
        case "text": base.buttonStyle(TextButtonStyle(tone: tone))
        case "cardSurface": base.buttonStyle(.cardSurface)
        default: base
        }
    }

    // MARK: Text field

    @ViewBuilder private var textField: some View {
        let properties = node.properties
        if let text = Bindings.string(properties.binding("text")) {
            let prompt = properties.text("prompt").map { Text($0) }
            let lines = properties.list("lineLimit")?.compactMap { value -> Int? in
                if case .integer(let whole) = value { return whole }
                return nil
            } ?? []
            let axis = StandardValues.axis(properties.string("axis")) ?? .horizontal
            let field = TextField(text: text, prompt: prompt, axis: axis) { prompt }
                .onSubmit { node.perform("submit") }
                .fieldSurface()
            if lines.count == 2, lines[0] >= 1, lines[0] <= lines[1] {
                field.lineLimit(lines[0]...lines[1])
            } else if lines.count == 1, lines[0] >= 1 {
                field.lineLimit(lines[0])
            } else {
                field
            }
        }
    }

    // MARK: Picker

    @ViewBuilder private var picker: some View {
        let properties = node.properties
        if let selection = Bindings.string(properties.binding("selection")) {
            let values = (properties.list("values") ?? []).compactMap { value -> String? in
                if case .string(let text) = value { return text }
                return nil
            }
            let picker = Picker(properties.text("title") ?? "", selection: selection) {
                ForEach(values.indices, id: \.self) { index in
                    option(at: index, values: values).tag(values[index])
                }
            }
            switch properties.string("style") {
            case "segmented": picker.pickerStyle(.segmented)
            case "inline": picker.pickerStyle(.inline)
            default: picker.pickerStyle(.menu)
            }
        }
    }

    /// The label of the picker's option at `index`: the child at that index, or the value as it is.
    @ViewBuilder private func option(at index: Int, values: [String]) -> some View {
        let children = node.node.children
        if children.indices.contains(index) {
            NodeView(
                node: children[index],
                path: node.path.appending("children").appending(index),
                locals: node.locals,
                context: context
            )
        } else {
            Text(values[index])
        }
    }

    // MARK: Progress

    @ViewBuilder private var progress: some View {
        let properties = node.properties
        let label = properties.text("label")
        let isRing = properties.string("style") == "ring"
        Group {
            if let value = properties.number("value") {
                ProgressView(value: min(max(value, 0), 1)) { label.map { Text($0) } }
            } else {
                ProgressView { label.map { Text($0) } }
            }
        }
        .modifier(RingProgress(isRing: isRing))
    }

    @ViewBuilder private var gauge: some View {
        let properties = node.properties
        let minimum = properties.number("minimum") ?? 0
        let maximum = max(properties.number("maximum") ?? 1, minimum + .ulpOfOne)
        let value = min(max(properties.number("value") ?? minimum, minimum), maximum)
        let tone = StandardValues.tone(properties.string("tone")) ?? .accent
        let gauge = Gauge(value: value, in: minimum...maximum) { Text(properties.text("label") ?? "") }
        switch properties.string("style") {
        case "ring": gauge.gaugeStyle(.ring(tone: tone))
        case "capacity": gauge.gaugeStyle(.capacity(tone: tone))
        default: gauge.gaugeStyle(.linearCapacity)
        }
    }
}

/// Draws progress as a ring, when asked.
private struct RingProgress: ViewModifier {
    let isRing: Bool

    func body(content: Content) -> some View {
        if isRing { content.progressViewStyle(.ring) } else { content }
    }
}

/// Typed bindings over a state binding: a write of the wrong kind can't be made.
enum Bindings {
    @MainActor
    static func bool(_ binding: Binding<Value>?) -> Binding<Bool>? {
        guard let binding else { return nil }
        return Binding(
            get: { if case .bool(let flag) = binding.wrappedValue { flag } else { false } },
            set: { binding.wrappedValue = .bool($0) }
        )
    }

    @MainActor
    static func integer(_ binding: Binding<Value>?) -> Binding<Int>? {
        guard let binding else { return nil }
        return Binding(
            get: { if case .integer(let whole) = binding.wrappedValue { whole } else { 0 } },
            set: { binding.wrappedValue = .integer($0) }
        )
    }

    @MainActor
    static func string(_ binding: Binding<Value>?) -> Binding<String>? {
        guard let binding else { return nil }
        return Binding(
            get: { if case .string(let text) = binding.wrappedValue { text } else { "" } },
            set: { binding.wrappedValue = .string($0) }
        )
    }
}
