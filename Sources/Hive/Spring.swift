import Foundation

/// Unit step response from rest. Sampling is independent of the display cadence,
/// so scrubbing and exporting calculate exactly the same displacement.
enum Spring {
    static func displacement(seconds: Double, frequency: Double, damping: Double) -> Double {
        guard seconds.isFinite, frequency.isFinite, damping.isFinite, frequency > 0, damping >= 0 else {
            return .nan
        }
        guard seconds > 0 else { return 0 }
        let t = 2 * Double.pi * frequency * seconds
        guard t.isFinite else { return .nan }
        if damping < 1 {
            let w = sqrt((1 - damping) * (1 + damping))
            return 1 - exp(-damping * t) * (cos(w * t) + damping * sin(w * t) / w)
        }
        if damping == 1 { return 1 - (1 + t) * exp(-t) }
        // Use the two real roots. Computing sinh and cosh directly would
        // overflow even for a well-settled, heavily damped spring.
        let fast = damping + sqrt(damping - 1) * sqrt(damping + 1)
        let slow = 1 / fast
        let start = exp(-slow * t)
        return 1 - start + slow * start * expm1(-(fast - slow) * t) / (fast - slow)
    }
}
