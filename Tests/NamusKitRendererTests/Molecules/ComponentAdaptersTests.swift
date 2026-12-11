import Foundation
import NamusKitCore
import NamusKitLanguage
import SwiftUI
import Testing
@testable import NamusKitRenderer

/// The registry of what the renderer draws: one adapter per component type, its own never replaced, and every schema
/// handed to the language's vocabulary.
struct ComponentAdaptersTests {
    static let tile = ComponentAdapter(ComponentSchema("app.Tile", properties: [.value("title", .text)])) { _ in
        EmptyView()
    }

    @Test func anAddedComponentIsDrawnAndRegistered() throws {
        var adapters = ComponentAdapters()
        try adapters.add(Self.tile)
        #expect(adapters.componentTypes.contains("app.Tile"))
        var registry = Registry()
        adapters.register(into: &registry)
        let vocabulary = Vocabulary(registry: registry)
        #expect(vocabulary.problems.isEmpty, "\(vocabulary.problems)")
        #expect(vocabulary.components["app.Tile"] != nil)
        for component in StandardComponent.allCases {
            #expect(vocabulary.components[component.type] == component.schema, "\(component.rawValue)")
        }
    }

    @Test func aTypeIsDrawnByOneAdapterOnly() throws {
        var adapters = ComponentAdapters()
        try adapters.add(Self.tile)
        #expect(throws: RendererError.duplicateComponent("app.Tile")) { try adapters.add(Self.tile) }
        let text = ComponentAdapter(ComponentSchema("Text")) { _ in EmptyView() }
        #expect(throws: RendererError.duplicateComponent("Text")) { try adapters.add(text) }
        let forEach = ComponentAdapter(ComponentSchema(.forEach)) { _ in EmptyView() }
        #expect(throws: RendererError.builtInComponent(.forEach)) { try adapters.add(forEach) }
    }

    @Test func aNativeScreenIsAddedOnce() throws {
        var adapters = ComponentAdapters()
        let camera = NativeScreenAdapter(NativeScreen("camera")) { _ in EmptyView() }
        try adapters.add(camera)
        #expect(adapters.nativeScreenIDs == ["camera"])
        #expect(throws: RendererError.duplicateNativeScreen("camera")) { try adapters.add(camera) }
    }

    @Test func everyStandardEnumerationIsDistinctAndNamesItsCases() {
        let names = StandardComponent.Enumerations.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(StandardComponent.Enumerations.all.allSatisfy { !$0.cases.isEmpty })
    }
}
