# 00_empu_core: Cortex-M3 IP configuration

**Status:** working (as `m3_blink/hw`). This folder only records the build-time knobs the tester design needs. The generator stays in `m3_blink/hw/gen_ip.ps1`.

## Purpose
This is the hard Cortex-M3 (Gowin_EMPU) that runs the test firmware: sequencing, sweeps, logging over UART. All its parameters are **build-time**: changing one means regenerating the IP and rebuilding the bitstream.

## Build-time parameters

| Parameter | Where | Proposed value | Range | Why it matters for testing |
|---|---|---|---|---|
| SRAM size | `NUM_BRAMS_n` in `config.v` | 8 (16 KB) | 1, 2, 4, 8 BSRAM pairs = 2–16 KB | Shmoo result buffers (e.g. 96×8 bytes = 768 B) |
| GPIO | `GOWIN_GPIO_SUPPORT` | on | | LED, simple handshake pins |
| UART0 | `GOWIN_UART0_SUPPORT` | on | | Console / result dump (pins 44 TX, 46 RX) |
| UART1 | `GOWIN_UART1_SUPPORT` | off | | Spare: could be a second, "reference" UART for `03_uart_tester` |
| APB2 | `GOWIN_APB2_SUPPORT` + `GOWIN_APB2_M1..M6_SUPPORT` | slots 1–6 | 1–12 | One slot per component (see `../README.md`) |
| User interrupts | `GOWIN_INT0_SUPPORT` … | INT0 only | 0–5 | `01_sys` gathers every block's IRQ into USER_INT0 (IRQn 1) |
| Timers | `GOWIN_TIMER0_SUPPORT` | optional | | SysTick is usually enough |
| sys_clk | top-level wiring | 27 MHz direct | 27 MHz, or PLLVR 72 MHz | Must equal the `CLK_HZ` value reported by `01_sys` |

## Clock options (build-time)

| Option | sys_clk / fabric clock | Note |
|---|---|---|
| A (default) | 27 MHz from pin 45 | Easy cycle maths (37.04 ns per cycle), already tested |
| B | 72 MHz via Gowin_PLLVR (IDIV=2, FBDIV=7, ODIV=16) | Finer timing resolution (13.9 ns per cycle). Untested. |

The tester peripherals run on `master_pclk`. Keep it the same clock as the fabric logic so there is no clock-domain crossing in the first version.

## Fixed facts (tested or from Gowin's header)
- Flash 32 KB @ `0x0`; SRAM @ `0x2000_0000`; GPIO0 @ `0x4001_0000` (tested).
- UART0 @ `0x4000_4000`; APB2 slot n @ `0x4000_2400 + 0x100(n−1)`; USER_INT0..5 IRQn = 1, 3, 4, 7, 13, 14 (Gowin header, untested).
- `master_prst` polarity: **unknown**. `01_sys` test T2 settles it.

## Test recipes
- **E1 memory:** link a firmware image that fills 15 KB of buffers, so a too-small `NUM_BRAMS` fails at link time, not at run time.
- **E2 clock:** read `SYS.CLK_HZ` and compare it with SysTick-timed `SYS.CYCLE` growth over 1 s. They should agree within 100 ppm.
