/* tn20k_rv register map (see hw/soc_top.v). */
#ifndef SOC_H
#define SOC_H
#include <stdint.h>

#define REG(a)      (*(volatile uint32_t *)(a))
#define LED         REG(0x80000000u)   /* bits[5:0], 1 = on */
#define BTN         REG(0x80000004u)   /* bit0 = S1 level */
#define UART_DATA   REG(0x80000008u)   /* W: send, R: oldest received byte (removes it) */
#define UART_STAT   REG(0x8000000Cu)
#define   UART_TX_BUSY  (1u << 0)
#define   UART_RX_VALID (1u << 1)
#define SOC_INFO    REG(0x80000010u)   /* 0x52560002 */

#define IRQ_PEND    REG(0x80000020u)   /* R: pending; W: 1 clears TIMER / BTN */
#define IRQ_EN      REG(0x80000024u)
#define   IRQ_TIMER     (1u << 0)
#define   IRQ_UART_RX   (1u << 1)      /* level: pending while the RX FIFO is not empty */
#define   IRQ_BTN       (1u << 2)
#define TIMER_LOAD  REG(0x80000030u)   /* period - 1, in clock cycles */
#define TIMER_COUNT REG(0x80000034u)
#define TIMER_CTRL  REG(0x80000038u)   /* bit0 enable; writing reloads the count */

/* PicoRV32 IRQ lines */
#define CPU_IRQ_ILLEGAL (1u << 1)      /* illegal instruction, EBREAK, ECALL */
#define CPU_IRQ_BUSERR  (1u << 2)      /* misaligned access */
#define CPU_IRQ_SOC     (1u << 3)      /* this SoC's interrupt controller */

#define CLK_HZ 27000000u

static inline uint32_t cycles(void) { uint32_t c; __asm__ volatile ("rdcycle %0" : "=r"(c)); return c; }

static inline void uart_putc(char c) { while (UART_STAT & UART_TX_BUSY) ; UART_DATA = (uint8_t)c; }
static inline int  uart_getc(void)   { return (UART_STAT & UART_RX_VALID) ? (int)(UART_DATA & 0xFF) : -1; }

#endif
