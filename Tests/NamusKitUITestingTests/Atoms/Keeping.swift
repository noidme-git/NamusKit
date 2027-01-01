import NamusKitUITesting
import SwiftUI

/// An object that lasts as long as the view that holds it.
final class Kept {}

/// A view that holds an object, to see how long the view is kept.
struct Keeping: View {
    let object: Kept

    var body: some View {
        Color(ComponentDirection.red).frame(width: 10, height: 10)
    }
}

#if os(iOS)
/// A view that hands the UIKit view it's hosted in to `host` once it's in a window: what a test keeps, as UIKit's own
/// debugging does, to see what the hosting view still holds once the drawing is over.
struct HandsOverItsHost: UIViewRepresentable {
    let host: HeldValue<UIView?>

    func makeUIView(context: Context) -> Part {
        Part(host: host)
    }

    func updateUIView(_ part: Part, context: Context) {}

    /// The part UIKit puts in the window, which is where its host is found.
    final class Part: UIView {
        private let host: HeldValue<UIView?>

        init(host: HeldValue<UIView?>) {
            self.host = host
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("made in code alone")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let view = window?.rootViewController?.view else { return }
            host.value = view
        }
    }
}
#endif
