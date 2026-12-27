#include <stdlib.h>
#include <string.h>
#include "mateless.h"

#define INLINE static inline

/* ==== 0. What the rest needs of the platform ==== */

#if defined(__GNUC__)
INLINE int lsb(U64 w) { return __builtin_ctzll(w); }
#elif defined(_MSC_VER) && defined(_WIN64)
#include <intrin.h>
INLINE int lsb(U64 w) { unsigned long i; _BitScanForward64(&i, w); return (int)i; }
#else
static const U8 LSB_OF[64] = {
    0, 1, 2, 53, 3, 7, 54, 27, 4, 38, 41, 8, 34, 55, 48, 28, 62, 5, 39, 46, 44, 42, 22, 9, 24, 35, 59, 56, 49, 18, 29, 11,
    63, 52, 6, 26, 37, 40, 33, 47, 61, 45, 43, 21, 23, 58, 17, 10, 51, 25, 36, 32, 60, 20, 57, 16, 50, 31, 19, 15, 30, 14, 13, 12};
INLINE int lsb(U64 w) { return LSB_OF[((w & (0 - w)) * 0x022FDD63CC95386DULL) >> 58]; }
#endif
#if defined(__GNUC__) && (defined(__POPCNT__) || defined(__aarch64__))
INLINE int count(U64 w) { return __builtin_popcountll(w); }
#else
INLINE int count(U64 w) {
    w -= (w >> 1) & 0x5555555555555555ULL;
    w = (w & 0x3333333333333333ULL) + ((w >> 2) & 0x3333333333333333ULL);
    return (int)((((w + (w >> 4)) & 0x0F0F0F0F0F0F0F0FULL) * 0x0101010101010101ULL) >> 56);
}
#endif
INLINE U64 multiply(U64 a, U64 b) { return a * b; }

static void stop(const char *why) {
    fprintf(stderr, "mateless: %s\n", why);
    abort();
}
static void *zeros(size_t n, size_t size) {
    void *a = calloc(n, size);
    if (!a) stop("out of memory");
    return a;
}
static U64 *new_u64(int n) { return zeros((size_t)n, sizeof(U64)); }
static void drop_u64(U64 *a) { free(a); }
static int *new_int(int n) { return zeros((size_t)n, sizeof(int)); }
static void drop_int(int *a) { free(a); }
#if FULL
static U8 *new_u8(int n) { return zeros((size_t)n, 1); }
static void *grow(void *a, size_t old, size_t size) {
    void *b = realloc(a, size);
    if (!b) stop("out of memory");
    memset((char *)b + old, 0, size - old);
    return b;
}
static int *grow_int(int *a, int old, int n) { return grow(a, (size_t)old * sizeof(int), (size_t)n * sizeof(int)); }
static U64 *grow_u64(U64 *a, int old, int n) { return grow(a, (size_t)old * sizeof(U64), (size_t)n * sizeof(U64)); }
#endif

