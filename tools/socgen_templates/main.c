/* Generated SoC firmware (template from tools/socgen_templates/main.c).
 * 1. Prints the SoC map + self-test results on the console (hard UART0, 115200 8N1).
 * 2. LED: slow blink (1 Hz) = every peripheral answered with the right ID and passed its
 *    self-test; fast blink (5 Hz) = something failed. Works without a USB-UART dongle.
 * Put your application after soc_check(). Peripherals: see bsp/soc.h (e.g. uartx_puts(UART_A, "hello\r\n")). */
#include "gowin_m3_min.h"
#include "soc.h"

static volatile uint32_t ms_ticks;
void SysTick_Handler(void) { ms_ticks++; }

static void delay_ms(uint32_t ms) { uint32_t t0 = ms_ticks; while ((ms_ticks - t0) < ms) ; }

static void con_puts(const char *s)
{
    while (*s) { while (UART0->STATE & 1u) ; UART0->DATA = (uint32_t)*s++; }
}

int main(void)
{
    SYSTICK->LOAD = SYSTEM_CORE_CLOCK / 1000u - 1u;
    SYSTICK->VAL  = 0;
    SYSTICK->CTRL = 7u;
    UART0->BAUDDIV = SYSTEM_CORE_CLOCK / 115200u;
    UART0->CTRL    = 1u;
    GPIO0->OUTENSET = 1u;

    con_puts("\r\n");
    int fails = soc_check(con_puts);
    con_puts(fails ? "RESULT: FAIL\r\n" : "RESULT: ALL PASS\r\n");

    uint32_t half = fails ? 100u : 500u;
    for (;;) {
        GPIO0->DATAOUT ^= 1u;
        delay_ms(half);
    }
}
