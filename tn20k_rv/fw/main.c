/* tn20k_rv: PicoRV32 SoC with a timer and a small interrupt controller.
 *   TIMER   IRQ advances the LED binary counter (4 Hz at reset; 't' changes the rate).
 *   UART_RX IRQ moves received bytes into a ring buffer; main() handles them.
 *   BTN     IRQ counts S1 presses; main() prints the count.
 * Commands: i = IRQ counts, t = next timer rate, h = help. Any other character is echoed as [c]. */
#include "soc.h"
#include "picorv32_ops.h"

static volatile uint32_t n_timer, n_rx, n_btn;
static volatile uint8_t  rx_buf[64];
static volatile uint32_t rx_head, rx_tail;          /* head written by IRQ, tail by main */
static volatile uint32_t led_count;

static void puts_(const char *s) { while (*s) { if (*s == '\n') uart_putc('\r'); uart_putc(*s++); } }
static void puthex(uint32_t v) { for (int i = 28; i >= 0; i -= 4) uart_putc("0123456789ABCDEF"[(v >> i) & 0xF]); }
static void putdec(uint32_t v)
{
    char b[11]; int i = 10; b[i] = 0;
    do { b[--i] = (char)('0' + v % 10); v /= 10; } while (v);
    puts_(&b[i]);
}

/* Called from start.S with IRQs held off. pending = PicoRV32 IRQ lines, pc = interrupted PC. */
void irq_handler(uint32_t pending, uint32_t pc)
{
    if (pending & (CPU_IRQ_ILLEGAL | CPU_IRQ_BUSERR)) {
        puts_(pending & CPU_IRQ_ILLEGAL ? "\n!! illegal instruction / ebreak near 0x"
                                        : "\n!! misaligned access near 0x");
        puthex(pc);
        puts_(", halted\n");
        LED = 0x2A;
        for (;;) ;
    }
    if (pending & CPU_IRQ_SOC) {
        uint32_t p = IRQ_PEND & IRQ_EN;
        if (p & IRQ_TIMER) {
            IRQ_PEND = IRQ_TIMER;                     /* write 1 to clear */
            n_timer++;
            LED = ++led_count & 0x3F;
        }
        if (p & IRQ_UART_RX) {                        /* level: drain the FIFO to clear it */
            int c;
            while ((c = uart_getc()) >= 0) {
                n_rx++;
                uint32_t next = (rx_head + 1) % sizeof rx_buf;
                if (next != rx_tail) { rx_buf[rx_head] = (uint8_t)c; rx_head = next; }
            }
        }
        if (p & IRQ_BTN) {
            IRQ_PEND = IRQ_BTN;
            n_btn++;
        }
    }
}

static void help(void)
{
    puts_("Commands: i = IRQ counts, t = next timer rate (4/16/1 Hz), h = help\n");
}

int main(void)
{
    static const uint32_t rates[] = { 4, 16, 1 };
    uint32_t rate_i = 0;

    puts_("\nPicoRV32 on Tang Nano 20K, 27 MHz, timer + interrupt controller\nINFO=0x");
    puthex(SOC_INFO);
    puts_("\n");
    help();

    TIMER_LOAD = CLK_HZ / rates[rate_i] - 1;
    TIMER_CTRL = 1;
    IRQ_PEND   = IRQ_TIMER | IRQ_BTN;               /* drop anything stale */
    IRQ_EN     = IRQ_TIMER | IRQ_UART_RX | IRQ_BTN;
    maskirq(0);                                       /* unmask all CPU IRQ lines (reset masks all) */

    uint32_t btn_seen = 0;
    for (;;) {
        while (rx_tail != rx_head) {
            char c = (char)rx_buf[rx_tail];
            rx_tail = (rx_tail + 1) % sizeof rx_buf;
            switch (c) {
            case 'h': case '?': help(); break;
            case 't':
                rate_i = (rate_i + 1) % (sizeof rates / sizeof rates[0]);
                TIMER_LOAD = CLK_HZ / rates[rate_i] - 1;
                TIMER_CTRL = 1;                       /* writing CTRL reloads the count */
                puts_("\ntimer "); putdec(rates[rate_i]); puts_(" Hz\n");
                break;
            case 'i': {
                uint32_t t0 = cycles();
                puts_("\ntimer="); putdec(n_timer);
                puts_(" rx=");     putdec(n_rx);
                puts_(" btn=");    putdec(n_btn);
                uint32_t dt = cycles() - t0;
                puts_(" (printing took "); putdec(dt); puts_(" cycles)\n");
                break;
            }
            default:
                uart_putc('['); uart_putc(c); uart_putc(']');
            }
        }
        if (n_btn != btn_seen) {
            btn_seen = n_btn;
            puts_("\nS1 pressed, count "); putdec(btn_seen); puts_("\n");
        }
    }
}
