/* Minimal register map for the Gowin EMPU M3 (CMSDK-based peripherals).
 * Lets the skeleton build without the Gowin SDK. When you have the SDK,
 * replace this with GOWIN_M3.h and check the base addresses there. */
#ifndef GOWIN_M3_MIN_H
#define GOWIN_M3_MIN_H
#include <stdint.h>

#define SYSTEM_CORE_CLOCK  27000000UL   /* must equal HCLK wired in hw/top.v */

/* CMSDK GPIO */
typedef struct {
    volatile uint32_t DATA;        /* 0x000 pin value            */
    volatile uint32_t DATAOUT;     /* 0x004 output latch         */
    uint32_t          _r0[2];
    volatile uint32_t OUTENSET;    /* 0x010 output enable set    */
    volatile uint32_t OUTENCLR;    /* 0x014 output enable clear  */
} GPIO_TypeDef;

/* CMSDK APB UART */
typedef struct {
    volatile uint32_t DATA;        /* 0x00 */
    volatile uint32_t STATE;       /* 0x04 bit0 TX full, bit1 RX full */
    volatile uint32_t CTRL;        /* 0x08 bit0 TX en, bit1 RX en     */
    volatile uint32_t INTSTATUS;   /* 0x0C */
    volatile uint32_t BAUDDIV;     /* 0x10 = HCLK / baud, min 16      */
} UART_TypeDef;

/* SysTick (core peripheral, address fixed by ARM) */
typedef struct {
    volatile uint32_t CTRL, LOAD, VAL, CALIB;
} SysTick_TypeDef;

#define GPIO0    ((GPIO_TypeDef    *) 0x40010000UL)  /* VERIFY in GOWIN_M3.h */
#define UART0    ((UART_TypeDef    *) 0x40004000UL)  /* VERIFY in GOWIN_M3.h */
#define SYSTICK  ((SysTick_TypeDef *) 0xE000E010UL)

#endif
