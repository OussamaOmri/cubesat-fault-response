#ifndef FRAME_H
#define FRAME_H
#include <stdint.h>
/* 5-byte frame to the FPGA: 0xA5, type (1 assessment, 2 heartbeat), severity, risk, CRC-8 of the three data bytes. */
uint8_t crc8_update(uint8_t crc, uint8_t data);
void frame_build(uint8_t out[5], uint8_t type, uint8_t sev, uint8_t risk);
/* model score and its alarm threshold -> severity (0 or 8..11) and risk (0..255) */
void assess(float score, float thr, uint8_t *sev, uint8_t *risk);
#endif
