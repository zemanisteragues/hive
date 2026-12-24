#if os(macOS)
import SwiftUI

struct TimelinePointer {
    let startLocation: CGPoint
    let location: CGPoint
    var translation: CGSize { CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y) }
}

/// Keep mouse capture when dragging outside the ruler or scrolling track bounds.
struct TimelineMouseSurface: NSViewRepresentable {
    var onDrag: (TimelinePointer) -> Void
    var onEnd: () -> Void = {}
    var onDoubleClick: (CGPoint) -> Void = { _ in }

    func makeNSView(context: Context) -> Surface { Surface(self) }
    func updateNSView(_ view: Surface, context: Context) { view.actions = self }

    final class Surface: NSView {
        var actions: TimelineMouseSurface
        private var start = CGPoint.zero
        override var isFlipped: Bool { true }
        init(_ actions: TimelineMouseSurface) {
            self.actions = actions
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil)
            actions.onDrag(TimelinePointer(startLocation: start, location: start))
            if event.clickCount == 2 { actions.onDoubleClick(start) }
        }
        override func mouseDragged(with event: NSEvent) {
            actions.onDrag(
                TimelinePointer(startLocation: start, location: convert(event.locationInWindow, from: nil)))
        }
        override func mouseUp(with event: NSEvent) { actions.onEnd() }
    }
}
#endif
