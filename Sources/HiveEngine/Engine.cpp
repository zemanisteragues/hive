#include "HiveEngine.h"
#include <algorithm>
#include <cmath>
#include <span>

namespace {
struct Cubic {
    double a, b, c;
    constexpr Cubic(double first, double second)
        : a(1 + 3 * (first - second)), b(3 * (second - 2 * first)), c(3 * first) {}
    double eval(double t) const { return ((a*t + b)*t + c)*t; }
    double slope(double t) const { return (3*a*t + 2*b)*t + c; }
};

// Solve Bezier time with bracketed Newton iterations. The bracket handles flat tangents.
double ease(const HiveKey& k, double x) {
    if (k.kind == 0) return x;
    if (k.kind == 1 || x == 0) return 0;
    const Cubic time{std::clamp(k.x1, 0., 1.), std::clamp(k.x2, 0., 1.)};
    const Cubic value{k.y1, k.y2};
    double t = x, lo = 0, hi = 1;
    // An absolute x threshold loses substantial value precision near a
    // horizontal time tangent. Bound the Newton correction in parameter
    // space, retaining bisection for stationary and out-of-bracket steps.
    for (int i = 0; i < 48; ++i) {
        const double delta = time.eval(t) - x;
        const double slope = time.slope(t);
        if (delta == 0 || std::abs(delta) <= slope * 1e-12 || hi - lo <= 1e-12) break;
        if (delta > 0) hi = t; else lo = t;
        const double candidate = slope > 1e-8 ? t - delta / slope : lo;
        t = candidate > lo && candidate < hi ? candidate : (lo + hi) * 0.5;
    }
    return value.eval(t);
}

double sample(std::span<const HiveKey> keys, double frame) {
    if (frame <= keys.front().frame) return keys.front().value;
    if (frame >= keys.back().frame) return keys.back().value;
    const auto next = std::upper_bound(keys.begin(), keys.end(), frame,
        [](double t, const HiveKey& key) { return t < key.frame; });
    const auto& left = *(next - 1);
    const double x = (frame-left.frame) / (next->frame-left.frame);
    return std::lerp(left.value, next->value, ease(left, x));
}
}

void hive_sample(const HiveKey* keys, size_t key_count, const HiveRange* ranges,
                 size_t track_count, double frame, double* output) {
    if (!ranges || !output) return;
    for (size_t i = 0; i < track_count; ++i) {
        const auto [offset, count] = ranges[i];
        output[i] = !keys || !std::isfinite(frame) || count == 0 ||
            offset > key_count || count > key_count - offset
            ? 0.0 : sample({keys + offset, count}, frame);
    }
}
