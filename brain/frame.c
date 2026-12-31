#include "frame.h"

uint8_t crc8_update(uint8_t crc, uint8_t data)
{
    crc ^= data;
    for (int i = 0; i < 8; i++) crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x07) : (uint8_t)(crc << 1);
    return crc;
}

void frame_build(uint8_t out[5], uint8_t type, uint8_t sev, uint8_t risk)
{
    out[0] = 0xA5; out[1] = type; out[2] = sev; out[3] = risk;
    out[4] = crc8_update(crc8_update(crc8_update(0, type), sev), risk);
}

void assess(float score, float thr, uint8_t *sev, uint8_t *risk)
{
    /* rescale so that the threshold becomes 0.5 */
    float p = score < thr ? 0.5f * score / thr : 0.5f + 0.5f * (score - thr) / (1.0f - thr);
    if (!(p >= 0.0f)) p = 0.0f;                 /* also catches NaN */
    if (p > 1.0f) p = 1.0f;
    *risk = (uint8_t)(int)(p * 255.0f + 0.5f);
    *sev = 0;
    if (p >= 0.5f) {
        int step = (int)((p - 0.5f) * 8.0f);
        *sev = (uint8_t)(8 + (step > 3 ? 3 : step));
    }
}
