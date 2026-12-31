#include "features.h"
#include <math.h>
#include <string.h>

void feat_init(feat_state_t *s) { s->n = 0; s->overflow = 0; }

void feat_push(feat_state_t *s, float v)
{
    if (s->n < FEAT_MAX_LEN) s->buf[s->n++] = v; else s->overflow = 1;
}

static uint16_t pos[FEAT_MAX_LEN + 20];
static uint8_t left_ok[FEAT_MAX_LEN + 20];             /* scratch, not reentrant */

/* One pass over x in the given direction. ok[i] = 1 if the signal drops by at least pmin below x[i] before it rises above x[i].
 * The stack holds the samples not yet exceeded, each with the lowest value since the one below it, so every sample is
 * pushed and popped once: the time grows with n, not n*n. */
static int drop_pass(const float *x, float *low, int n, float pmin, int from_right, uint8_t *ok, const uint8_t *peak)
{
    int sp = 0, count = 0;
    for (int k = 0; k < n; k++) {
        int i = from_right ? n - 1 - k : k;
        float m = x[i];
        while (sp && x[pos[sp - 1]] <= x[i]) { sp--; if (low[sp] < m) m = low[sp]; }
        pos[sp] = (uint16_t)i; low[sp++] = m;
        int good = x[i] - m >= pmin;
        if (peak) count += good && (peak[i] & 3) == 3; else ok[i] = (uint8_t)good;
    }
    return count;
}

/* scipy.signal.find_peaks(x, prominence=0.1*(max-min)) peak count: same plateau and prominence rules.
 * low = scratch of at least n floats. */
static int count_peaks(const float *x, int n, float *low)
{
    if (n < 3) return 0;
    float lo = x[0], hi = x[0];
    for (int i = 1; i < n; i++) { if (x[i] < lo) lo = x[i]; if (x[i] > hi) hi = x[i]; }
    const float pmin = 0.1f * (hi - lo);
    drop_pass(x, low, n, pmin, 0, left_ok, 0);
    int imax = n - 1;
    for (int i = 1; i < imax; i++) {             /* bit 1 marks the middle of every local maximum */
        if (x[i - 1] < x[i]) {
            int ahead = i + 1;
            while (ahead < imax && x[ahead] == x[i]) ahead++;
            if (x[ahead] < x[i]) { left_ok[(i + ahead - 1) / 2] |= 2; i = ahead; }
        }
    }
    return drop_pass(x, low, n, pmin, 1, 0, left_ok);
}

static float variance(const float *x, int n)
{
    if (n < 1) return 0.0f;
    float m = 0.0f;
    for (int i = 0; i < n; i++) m += x[i];
    m /= (float)n;
    float v = 0.0f;
    for (int i = 0; i < n; i++) { float d = x[i] - m; v += d * d; }
    return v / (float)n;
}

/* np.convolve(x, ones(k)/k, mode="same"): output length max(n,k), start offset (min(n,k)-1)/2 */
static int smooth(const float *x, int n, int k, float *y)
{
    int S = n > k ? n : k, start = ((n < k ? n : k) - 1) / 2;
    for (int i = 0; i < S; i++) {
        int m = i + start;
        int lo = m - (k - 1); if (lo < 0) lo = 0;
        int hi = m;           if (hi > n - 1) hi = n - 1;
        float acc = 0.0f;
        for (int j = lo; j <= hi; j++) acc += x[j];
        y[i] = acc / (float)k;
    }
    return S;
}

static float fin(float v) { return isfinite(v) ? v : 0.0f; }

void feat_finish(const feat_state_t *s, float duration_s, float out[N_FEATURES])
{
    memset(out, 0, sizeof(float) * N_FEATURES);
    const int n = s->n;
    if (n < 3) return;
    const float *x = s->buf;

    float mean = 0.0f;
    for (int i = 0; i < n; i++) mean += x[i];
    mean /= (float)n;
    float m2 = 0.0f, m3 = 0.0f, m4 = 0.0f;
    for (int i = 0; i < n; i++) { float d = x[i] - mean, d2 = d * d; m2 += d2; m3 += d2 * d; m4 += d2 * d2; }
    m2 /= (float)n; m3 /= (float)n; m4 /= (float)n;

    out[F_MEAN] = mean;
    out[F_VAR] = m2;
    out[F_STD] = sqrtf(m2);
    out[F_SKEW] = fin(m3 / (m2 * sqrtf(m2)));
    out[F_KURTOSIS] = fin(m4 / (m2 * m2) - 3.0f);
    static float t1[FEAT_MAX_LEN + 20], t2[FEAT_MAX_LEN + 20];   /* scratch, not reentrant */
    out[F_N_PEAKS] = (float)count_peaks(x, n, t2);
    out[F_SMOOTH10_PEAKS] = (float)count_peaks(t1, smooth(x, n, 10, t1), t2);
    out[F_SMOOTH20_PEAKS] = (float)count_peaks(t1, smooth(x, n, 20, t1), t2);
    for (int i = 0; i < n - 1; i++) t1[i] = x[i + 1] - x[i];
    out[F_DIFF_PEAKS] = (float)count_peaks(t1, n - 1, t2);
    out[F_DIFF_VAR] = variance(t1, n - 1);
    for (int i = 0; i < n - 2; i++) t2[i] = t1[i + 1] - t1[i];
    out[F_DIFF2_PEAKS] = (float)count_peaks(t2, n - 2, t1);
    out[F_DIFF2_VAR] = variance(t2, n - 2);
    out[F_VAR_DIV_DURATION] = duration_s > 0.0f ? fin(m2 / duration_s) : 0.0f;
    out[F_VAR_DIV_LEN] = m2 / (float)n;
}
