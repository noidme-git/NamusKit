import SwiftUI
import Testing
@testable import NamusKitUI

/// Every public component, drawn once off screen in each colour scheme, under a tinted brand: a smoke check that no
/// body traps or loops. What each draws is covered by the tests of its logic; this only proves they all render.
@MainActor
struct ComponentRenderingTests {
    @Test("Every component renders", arguments: [ColorScheme.light, .dark])
    func rendersEveryComponent(colorScheme: ColorScheme) {
        let theme = Theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true, typography: Typography(design: .rounded)))
        let renderer = ImageRenderer(content: Gallery().theme(theme).environment(\.colorScheme, colorScheme))
        renderer.proposedSize = ProposedViewSize(width: 390, height: nil)
        #expect(renderer.cgImage != nil)
    }
}

private struct Gallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(verbatim: "Title").textStyle(.title)
            HStack {
                Button { } label: { Text(verbatim: "Primary") }.buttonStyle(.primary)
                Button { } label: { Text(verbatim: "Secondary") }.buttonStyle(.secondary)
                Button(role: .destructive) { } label: { Text(verbatim: "Delete") }.buttonStyle(.primary)
                Button { } label: { Text(verbatim: "Glass") }.buttonStyle(.glassSurface(.clear))
            }
            .controlSize(.large)
            HStack {
                IconButton("Share", systemImage: "square.and.arrow.up") { }
                IconButton("Add", systemImage: "plus", style: .primary) { }
                IconButton("Delete", systemImage: "trash", style: .secondary, role: .destructive) { }
                IconButton("Favourite", systemImage: "star.fill", style: .borderless(.warning)) { }
                IconButton("Close", systemImage: "xmark", style: .glassSurface(.regular.tinted())) { }
                    .disabled(true)
                IconButton("Remove", systemImage: "trash", style: .glassSurface(.clear), role: .destructive) { }
            }
            HStack {
                Avatar("Ada Lovelace")
                Avatar("", size: .small)
                Avatar("Design team", systemImage: "person.3.fill", size: .large)
                Badge(count: 0)
                Badge(count: 7)
                Badge(count: 1_000)
                Badge("New", tone: .success)
                Badge(count: 3).badgeProminence(.decreased)
            }
            HStack {
                Chip("Design", systemImage: "paintbrush")
                Chip("Selected", isSelected: true)
                Toggle(isOn: .constant(true)) { Text(verbatim: "Unread") }.toggleStyle(.chip)
            }
            ListRow(Text(verbatim: "Ada Lovelace"), subtitle: Text(verbatim: "Online")) {
                Avatar("Ada Lovelace")
            } trailing: {
                Badge(count: 2)
            }
            ListRow(Text(verbatim: "Wi-Fi"))
            ListRow(LocalizedStringResource("Version", bundle: #bundle), trailing: { Text(verbatim: "1.0") })
            ListRow("Storage", subtitle: Text(verbatim: "12 GB")) { Image(systemName: "internaldrive") }
            Banner(
                Text(verbatim: "Offline"),
                message: Text(verbatim: "Messages send later."),
                systemImage: "wifi.slash",
                tone: .warning,
                isPresented: .constant(true)
            ) {
                Button { } label: { Text(verbatim: "Settings") }
            }
            Banner(Text(verbatim: "Saved"), systemImage: "checkmark.circle", tone: .success)
            Banner(Text(verbatim: "Hidden"), isPresented: .constant(false))
            TextField(text: .constant("")) { Text(verbatim: "Email") }
                .fieldSurface(isFocused: true, isInvalid: false)
            Text(verbatim: "Floating")
                .padding(Spacing.medium)
                .glassSurface(.regular.tinted().interactive(), in: RoundedRectangle(cornerRadius: CornerRadius.large))
                .motion(.standard, value: 1)
                .minimumHitArea()
            EmptyState(
                Text(verbatim: "No Messages"),
                systemImage: "tray",
                description: Text(verbatim: "New messages appear here.")
            ) {
                Button { } label: { Text(verbatim: "Start") }.buttonStyle(.primary)
            }
        }
        .padding(Spacing.large)
    }
}
