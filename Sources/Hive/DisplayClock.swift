import QuartzCore
import SwiftUI

// Display times can change cadence as a window moves between screens. Never
// count callbacks to compute animation time, or catch up after suspension.
struct DisplayTiming {
    private var previous: CFTimeInterval?

    mutating func step(to timestamp: CFTimeInterval) -> Double? {
        guard timestamp.isFinite else { return nil }
        defer { previous = timestamp }
        guard let previous else { return nil }
        let elapsed = timestamp - previous
        return elapsed > 0 && elapsed <= 0.25 ? elapsed : nil
    }
}

#if os(macOS)
private typealias ClockSurface = NSView
#else
private typealias ClockSurface = UIView
#endif

@MainActor
private struct DisplayClock {
    let preferredFramesPerSecond: Int
    let advance: (Double) -> Void

    @MainActor
    final class Coordinator: NSObject {
        var link: CADisplayLink?
        var advance: ((Double) -> Void)?
        private var timing = DisplayTiming()

        @objc func frame(_ sender: CADisplayLink) {
            if let elapsed = timing.step(to: sender.targetTimestamp) { advance?(elapsed) }
        }

        func stop() {
            link?.invalidate()
            link = nil
            advance = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func attach(to view: ClockSurface, coordinator: Coordinator) {
        let action = #selector(Coordinator.frame(_:))
        #if os(macOS)
        let link = view.displayLink(target: coordinator, selector: action)
        #else
        let link = CADisplayLink(target: coordinator, selector: action)
        #endif
        coordinator.link = link
        configure(coordinator)
        link.add(to: .main, forMode: .common)
    }

    private func configure(_ coordinator: Coordinator) {
        coordinator.advance = advance
        let target = Float(min(120, max(10, preferredFramesPerSecond)))
        if let link = coordinator.link, link.preferredFrameRateRange.preferred != target {
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: min(30, target), maximum: target, preferred: target)
        }
    }
}

#if os(macOS)
extension DisplayClock: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        attach(to: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { configure(context.coordinator) }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }
}
#else
extension DisplayClock: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        attach(to: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { configure(context.coordinator) }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.stop() }
}
#endif

extension View {
    func playbackClock(running: Bool, preferredFramesPerSecond: Int = 120, advance: @escaping (Double) -> Void)
        -> some View
    {
        background {
            if running {
                DisplayClock(preferredFramesPerSecond: preferredFramesPerSecond, advance: advance)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
