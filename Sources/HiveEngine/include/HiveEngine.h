#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    double frame, value;
    double x1, y1, x2, y2;
    int32_t kind; // 0 linear, 1 hold, 2 cubic
} HiveKey;
typedef struct { size_t offset, count; } HiveRange;

// Buffers are owned by the caller. No state is retained between frames.
void hive_sample(const HiveKey* keys, size_t key_count, const HiveRange* ranges,
                 size_t track_count, double frame, double* output);
#ifdef __cplusplus
}
#endif
