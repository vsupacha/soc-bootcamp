/* tester_common.h - shared helpers for the tester APB2 peripherals (draft).
 * Addresses per Gowin gw1ns4c.h (APB2MASTERn_BASE); not yet tested on hardware. */
#ifndef TESTER_COMMON_H
#define TESTER_COMMON_H

#include <stdint.h>
#include <stddef.h>

#define APB2_SLOT(n)      (0x40002400UL + 0x100UL * ((n) - 1))

/* Common register offsets / bits (see components/README.md) */
#define REG_ID            0x00
#define REG_CTRL          0x04
#define REG_STATUS        0x08
#define REG_INFO          0x38   /* [31:24] major [23:16] minor [15:8] instance [7:0] slot */
#define REG_CLK_HZ        0x3C

#define CTRL_GO           (1u << 0)
#define CTRL_ABORT        (1u << 1)
#define CTRL_IRQ_EN       (1u << 8)

#define ST_BUSY           (1u << 0)
#define ST_DONE           (1u << 1)
#define ST_PASS           (1u << 2)
#define ST_ERR            (1u << 3)

#define FOURCC(a,b,c,d)   (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | \
                           ((uint32_t)(c) << 8)  |  (uint32_t)(d))

/* Every block starts with the same header so generic code can probe it. */
typedef struct {
    volatile const uint32_t ID;      /* 0x00 */
    volatile uint32_t       CTRL;    /* 0x04 */
    volatile uint32_t       STATUS;  /* 0x08 */
} TESTER_Hdr;

typedef enum { T_OK = 0, T_BAD_ID, T_TIMEOUT, T_FAIL, T_BUSY } t_result;

/* ns -> cycles, rounded to nearest, for a given fabric clock. */
static inline uint32_t ns_to_cycles(uint32_t ns, uint32_t clk_hz)
{
    return (uint32_t)(((uint64_t)ns * clk_hz + 500000000ULL) / 1000000000ULL);
}

/* NCO increment for f_out with a 32-bit accumulator: INC = f_out / f_clk * 2^32. */
static inline uint32_t nco_inc(uint32_t f_out_hz, uint32_t clk_hz)
{
    return (uint32_t)((((uint64_t)f_out_hz << 32) + clk_hz / 2) / clk_hz);
}

/* Apply a ppm offset to an NCO increment (ppm may be negative). */
static inline uint32_t nco_inc_ppm(uint32_t inc, int32_t ppm)
{
    return (uint32_t)((int64_t)inc + ((int64_t)inc * ppm) / 1000000LL);
}

/* Start a block and wait for DONE (polling). Returns T_TIMEOUT after `spins`. */
static inline t_result tester_run(TESTER_Hdr *h, uint32_t spins)
{
    if (h->STATUS & ST_BUSY) return T_BUSY;
    h->STATUS = ST_DONE | ST_ERR;            /* W1C old flags */
    h->CTRL  |= CTRL_GO;
    while (!(h->STATUS & ST_DONE))
        if (spins-- == 0) { h->CTRL |= CTRL_ABORT; return T_TIMEOUT; }
    return (h->STATUS & ST_PASS) ? T_OK : T_FAIL;
}

#endif
