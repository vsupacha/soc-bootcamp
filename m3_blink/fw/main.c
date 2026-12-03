/* Tang Nano 4K Cortex-M3: blink LED at 2 Hz + print "Hello from M3" on UART0 */
#include "gowin_m3_min.h"

static volatile uint32_t ms_ticks;
void SysTick_Handler(void) { ms_ticks++; }

static void delay_ms(uint32_t ms)
{
    uint32_t start = ms_ticks;
    while ((ms_ticks - start) < ms) ;
}

static void uart_putc(char c)
{
    while (UART0->STATE & 1u) ;          /* wait while TX buffer full */
    UART0->DATA = (uint32_t)c;
}

static void uart_puts(const char *s) { while (*s) uart_putc(*s++); }

int main(void)
{
    /* 1 ms tick: LOAD = HCLK/1000 - 1, core clock, IRQ on, enable */
    SYSTICK->LOAD = SYSTEM_CORE_CLOCK / 1000u - 1u;
    SYSTICK->VAL  = 0;
    SYSTICK->CTRL = 7u;

    /* UART0 115200 8N1. Integer divider: 27e6/115200 = 234.375 -> 234,
     * baud error +0.16 %. Compare with the 4 ppm NCO in the FPGA lab. */
    UART0->BAUDDIV = SYSTEM_CORE_CLOCK / 115200u;
    UART0->CTRL    = 1u;                 /* TX enable */

    GPIO0->OUTENSET = 1u;                /* GPIO0 bit 0 = output (LED) */

    for (;;) {
        GPIO0->DATAOUT ^= 1u;            /* toggle every 250 ms -> 2 Hz */
        if (GPIO0->DATAOUT & 1u) uart_puts("Hello from M3\r\n");
        delay_ms(250);
    }
}
