// Tang Nano 4K - Cortex-M3 (hard core) blink, top level
// The M3, its AHB matrix, APB bridge, memory and CMSDK peripherals are all
// inside the Gowin_EMPU_M3 IP. This file only wires clock, reset and pins.
//
// Generate the IP first (Gowin EDA > IP Core Generator > Gowin_EMPU_M3):
//   GPIO: enabled   UART0: enabled   SRAM: 16 KB (must match fw/gowin_m3.ld)
// Then CHECK the port list in the generated src/gowin_empu/gowin_empu.v and
// fix the instance below if names differ between IP versions.
module top (
    input  wire clk,       // 27 MHz crystal, pin 45
    input  wire rst_n,     // button, pin 15 (active low, pulled up)
    output wire led,       // pin 10
    output wire uart_tx    // pin 8  -> external 3.3 V USB-UART RX
);
    // RX unused (pin 9 is the dedicated DONE pin). Pick a free pin for labs that receive.
    wire uart_rx = 1'b1;   // idle high
    wire [15:0] gpio_in;
    wire [15:0] gpio_out;
    wire [15:0] gpio_oe;

    Gowin_EMPU_Top u_m3 (
        .sys_clk   (clk),          // HCLK = 27 MHz -> SYSTEM_CORE_CLOCK in fw
        .reset_n   (rst_n),
        .gpioin    (gpio_in),
        .gpioout   (gpio_out),
        .gpioouten (gpio_oe),
        .uart0_txd (uart_tx),
        .uart0_rxd (uart_rx)
    );
    // Some IP versions expose a single "inout [15:0] gpio" instead of
    // gpioin/gpioout/gpioouten. Then route gpio[0] to an inout led port.

    assign led     = gpio_oe[0] ? gpio_out[0] : 1'b0;   // GPIO0 bit 0 -> LED
    assign gpio_in = {15'b0, led};                       // read-back, unused
endmodule
