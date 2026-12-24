import NamusKitUI
import SwiftUI

/// The samples of the templates for browsing and buying, over a camera or a stream, and of a Live Activity, apart
/// from the view's body so it stays short. The gallery reads them with the group's view.
extension TemplateSampleView {
    /// The samples of the templates for browsing and buying: a grid with its modules and one whose next page failed, a
    /// sheet of choices, a shop's aisles, a camera and a stream; nothing for the other samples, which the group's view
    /// draws.
    @ViewBuilder
    var browsingSample: some View {
        switch sample {
        case .gridTemplateModules:
            gridWithModules
        case .gridTemplatePageFailed:
            // A request for more failed before the drawing, as it would have offline: Try Again after the cards.
            GridTemplate(failedRequest: 1, loadMore: {}, items: { cards })
        case .sheetTemplate:
            SheetTemplate(String("Delivery options")) {
                VStack(alignment: .leading) {
                    ListRow(Text(verbatim: "Standard"), subtitle: Text(verbatim: "Arrives Thursday"))
                    ListRow(Text(verbatim: "Express"), subtitle: Text(verbatim: "Arrives tomorrow"))
                }
            } bar: {
                ActionBar(primary: BarAction(Text(verbatim: "Choose")) {})
            }
        case .categoryBrowserTemplate:
            Self.categoryBrowser
        case .cameraTemplate:
            Self.camera
        case .liveStreamTemplate:
            Self.liveStream
        default:
            EmptyView()
        }
    }

    /// A grid with a banner above its cards, a row of deals across it after the second card, and its end row, as
    /// there's no more to ask for.
    var gridWithModules: some View {
        GridTemplate {
            ForEach(["Linen shirt", "Desk lamp", "Running shoes", "Water bottle"], id: \.self) { name in
                card(name)
                if name == "Desk lamp" {
                    ListRow(Text(verbatim: "Today's deals"), subtitle: Text(verbatim: "Up to 40% off"))
                        .surface(.card)
                        .gridFullWidth()
                }
            }
        } modules: {
            Banner(Text(verbatim: "Free delivery this week"), systemImage: "shippingbox", tone: .success)
        } end: {
            Text(verbatim: "That's everything")
                .textRole(.secondary)
        }
    }

    /// A card: a picture's place on the theme's card surface over its `name`.
    func card(_ name: String) -> some View {
        VStack(alignment: .leading) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .surface(.card)
            Text(verbatim: name)
        }
    }

    /// A shop's aisles in the rail, Fruit chosen, and what Fruit holds beside them, under the shop's search.
    static var categoryBrowser: some View {
        CategoryBrowserTemplate(items: DisplaySampleView.aisles, selection: .constant("Fruit")) { aisle in
            Label(aisle.id, systemImage: aisle.symbol)
        } pane: { aisle in
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(Text(verbatim: aisle.id))
                ForEach(["Apples", "Bananas", "Mangoes", "Oranges"], id: \.self) { name in
                    Text(verbatim: name)
                }
            }
        } search: {
            SearchField(String("Search for products"), text: .constant(""))
        }
    }

    /// A camera scanning, where to aim over it and a shutter under it.
    static var camera: some View {
        CameraTemplate(mode: .scan) {
            // A stand-in for the app's camera, which stays in the app.
            ImagePlaceholder()
        } overlay: {
            ViewfinderFrame()
                .frame(width: 220, height: 220)
        } controls: {
            ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
        }
    }

    /// A stream that's on now: its host and how many watch, a product pinned over its chat.
    static var liveStream: some View {
        LiveStreamTemplate(phase: .live) {
            // A stand-in for the app's player, which stays in the app.
            ImagePlaceholder()
        } header: {
            HStack {
                Avatar("Asha Rao", size: .small)
                Text(verbatim: "Asha Rao")
                Spacer()
                CountText(1_240)
            }
        } pinned: { _ in
            ListRow(Text(verbatim: "Linen shirt"), subtitle: Text(verbatim: "₹1,240"))
        } chat: {
            VStack(alignment: .leading) {
                Text(verbatim: "Is it in blue?")
                Text(verbatim: "Love the colour")
            }
        }
    }

    /// An order's progress on the lock screen: packed, arriving between two fixed days, so the gallery draws the same
    /// dates each time.
    static var liveProgress: some View {
        LiveProgressTemplate(
            .lockScreen,
            stages: [
                ProgressStep(id: "placed", title: Text(verbatim: "Placed"), status: .complete),
                ProgressStep(id: "packed", title: Text(verbatim: "Packed"), status: .current),
                ProgressStep(id: "sent", title: Text(verbatim: "Sent"), status: .upcoming),
                ProgressStep(id: "arrived", title: Text(verbatim: "Arrived"), status: .upcoming)
            ],
            arrival: Date(timeIntervalSince1970: 1_796_000_000)...Date(timeIntervalSince1970: 1_796_172_800)
        ) {
            Text(verbatim: "Your order")
        } brand: {
            Icon(systemImage: "shippingbox.fill")
        }
    }
}
