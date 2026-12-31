/* The brain on the NUCLEO-F103RB (STM32F103RB, plain register code).
   The PC sends one telemetry segment; the board computes the features and the model, answers the PC and sends the frame
   to the FPGA on USART1 (PA9). While waiting it sends a heartbeat frame every 50 ms, so the FPGA knows the brain is alive.

   PC -> board : 0xB5, len (u16), duration (f32), len x f32 samples, crc8 of everything after 0xB5.  921600 baud.
   board -> PC : frame (5 bytes), ok (u8), score (f32), cycles for features (u32), cycles for model (u32), 14 x f32 features.
   PC -> board : 0xB6. board -> PC : 1 byte, 1 if the blue button B1 was pressed since the last time (for the demo).
   A damaged request is answered with ok = 0 and a frame of 0xFF bytes. A half request is dropped after 50 ms. */
#include <stdint.h>
#include <string.h>
#include "features.h"
#include "model_gbt.h"
#include "frame.h"

#define REG(a) (*(volatile uint32_t *)(a))
#define RCC_CR       REG(0x40021000)
#define RCC_CFGR     REG(0x40021004)
#define RCC_AHBENR   REG(0x40021014)
#define RCC_APB2ENR  REG(0x40021018)
#define RCC_APB1ENR  REG(0x4002101C)
#define FLASH_ACR    REG(0x40022000)
#define GPIOA_CRL    REG(0x40010800)
#define GPIOA_CRH    REG(0x40010804)
#define GPIOA_ODR    REG(0x4001080C)
#define GPIOC_IDR    REG(0x40011008)    /* PC13 = blue button, 0 when pressed */
#define USART1_SR    REG(0x40013800)
#define USART1_DR    REG(0x40013804)
#define USART1_BRR   REG(0x40013808)
#define USART1_CR1   REG(0x4001380C)
#define USART2_SR    REG(0x40004400)
#define USART2_DR    REG(0x40004404)
#define USART2_BRR   REG(0x40004408)
#define USART2_CR1   REG(0x4000440C)
#define USART2_CR3   REG(0x40004414)
#define DMA1_CCR6    REG(0x4002006C)
#define DMA1_CNDTR6  REG(0x40020070)
#define DMA1_CPAR6   REG(0x40020074)
#define DMA1_CMAR6   REG(0x40020078)
#define DEMCR        REG(0xE000EDFC)
#define DWT_CTRL     REG(0xE0001000)
#define DWT_CYCCNT   REG(0xE0001004)    /* counts CPU cycles: used as the clock and for timing */

#define CPU_HZ 72000000u
#define BAUD   921600u
#define MS     (CPU_HZ / 1000u)

/* Bytes from the PC go into this ring buffer by DMA, so none is lost while the CPU is busy sending a heartbeat. */
static volatile uint8_t rx_buf[256];
static uint32_t rx_tail, last_beat;
static feat_state_t st;
static uint8_t button;

static void clock_72mhz(void)
{
    RCC_CR |= (1u << 16) | (1u << 18);                   /* 8 MHz clock from the ST-Link */
    while (!(RCC_CR & (1u << 17))) {}
    FLASH_ACR = 0x12;                                    /* 2 wait states */
    RCC_CFGR = (1u << 16) | (7u << 18) | (4u << 8);      /* PLL x9, APB1 = half speed */
    RCC_CR |= 1u << 24;
    while (!(RCC_CR & (1u << 25))) {}
    RCC_CFGR |= 2u;
    while (((RCC_CFGR >> 2) & 3u) != 2u) {}
}

static void init(void)
{
    clock_72mhz();
    RCC_APB2ENR |= (1u << 2) | (1u << 4) | (1u << 14);   /* GPIOA, GPIOC, USART1 */
    RCC_APB1ENR |= 1u << 17;                             /* USART2 */
    RCC_AHBENR |= 1u;                                    /* DMA1 */
    GPIOA_CRL = (GPIOA_CRL & ~(0xFu << 8) & ~(0xFu << 20)) | (0xAu << 8) | (0x2u << 20);   /* PA2 TX, PA5 LED */
    GPIOA_CRH = (GPIOA_CRH & ~(0xFu << 4)) | (0xAu << 4);                                  /* PA9 TX to the FPGA */
    USART1_BRR = (CPU_HZ + BAUD / 2) / BAUD;
    USART1_CR1 = (1u << 13) | (1u << 3);
    USART2_BRR = (CPU_HZ / 2 + BAUD / 2) / BAUD;
    DMA1_CPAR6 = 0x40004404; DMA1_CMAR6 = (uint32_t)rx_buf; DMA1_CNDTR6 = sizeof rx_buf;
    DMA1_CCR6 = (1u << 7) | (1u << 5) | 1u;              /* increment, circular, on */
    USART2_CR3 = 1u << 6;                                /* receive by DMA */
    USART2_CR1 = (1u << 13) | (1u << 3) | (1u << 2);
    DEMCR |= 1u << 24;
    DWT_CTRL |= 1u;
}

static void to_fpga(const uint8_t f[5])
{
    for (int i = 0; i < 5; i++) { while (!(USART1_SR & (1u << 7))) {} USART1_DR = f[i]; }
}

static void heartbeat(void)                              /* called whenever the program waits */
{
    if (!(GPIOC_IDR & (1u << 13))) button = 1;
    if (DWT_CYCCNT - last_beat < 50 * MS) return;
    uint8_t f[5];
    frame_build(f, 2, 0, 0);
    to_fpga(f);
    last_beat = DWT_CYCCNT;
}

/* Next byte from the PC. Returns 0 if none arrives within 50 ms. */
static int get(uint8_t *b)
{
    uint32_t t0 = DWT_CYCCNT;
    while ((sizeof rx_buf - DMA1_CNDTR6) % sizeof rx_buf == rx_tail) {
        heartbeat();
        if (DWT_CYCCNT - t0 > 50 * MS) return 0;
    }
    *b = rx_buf[rx_tail];
    rx_tail = (rx_tail + 1) % sizeof rx_buf;
    return 1;
}

static int get_n(void *p, int n, uint8_t *crc)
{
    uint8_t *b = p;
    for (int i = 0; i < n; i++) { if (!get(&b[i])) return 0; *crc = crc8_update(*crc, b[i]); }
    return 1;
}

static void to_pc(const void *p, int n)
{
    const uint8_t *b = p;
    for (int i = 0; i < n; i++) { while (!(USART2_SR & (1u << 7))) heartbeat(); USART2_DR = b[i]; }
}

int main(void)
{
    init();
    for (;;) {
        uint8_t start, crc = 0, rx_crc;
        uint16_t len, k = 0;
        float duration, v;
        if (!get(&start)) continue;
        if (start == 0xB6) { to_pc(&button, 1); button = 0; continue; }
        if (start != 0xB5) continue;
        if (!get_n(&len, 2, &crc) || !get_n(&duration, 4, &crc)) continue;
        feat_init(&st);
        for (; k < len && get_n(&v, 4, &crc); k++) feat_push(&st, v);
        if (k < len || !get(&rx_crc)) continue;

        uint8_t ok = rx_crc == crc && len >= 1 && len <= FEAT_MAX_LEN, frame[5];
        float f[N_FEATURES] = {0}, score = 0.0f;
        uint32_t c_feat = 0, c_model = 0;
        memset(frame, 0xFF, sizeof frame);
        if (ok) {
            uint8_t sev, risk;
            uint32_t t0 = DWT_CYCCNT;
            feat_finish(&st, duration, f);
            uint32_t t1 = DWT_CYCCNT;
            score = gbt_predict_proba(f);
            c_feat = t1 - t0; c_model = DWT_CYCCNT - t1;
            assess(score, GBT_OP_THR, &sev, &risk);
            frame_build(frame, 1, sev, risk);
            to_fpga(frame);
        }
        to_pc(frame, 5); to_pc(&ok, 1); to_pc(&score, 4); to_pc(&c_feat, 4); to_pc(&c_model, 4); to_pc(f, sizeof f);
        if (ok && frame[2] >= 8) GPIOA_ODR |= 1u << 5;   /* LED on: anomaly (severity 8 or more) */
        else GPIOA_ODR &= ~(1u << 5);
    }
}
