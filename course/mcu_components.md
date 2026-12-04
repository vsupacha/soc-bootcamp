# Building a "normal MCU" on the Tang Nano 4K: key components

**Status:** reference notes, 2026-12-04. Collected from four public repos and checked against our own working `m3_blink`. Each fact says where it came from and whether we have tested it on the board.

Sources:
- **[S]** sbaldzenka/TangNano4k_examples: `gowin_arm_m3_uart`, `gowin_arm_m3_hello_world` (Gowin EDA 1.9.8.06, Gowin MCU Designer + GCC). This is the best source: it includes Gowin's full firmware package (`gw1ns4c.h`, startup, drivers).
- **[H]** hi631/tang-nano-4K: `cm3_mcu` (EMPU + PLL at 72 MHz), `cm3_led` (firmware). No license file, so read it but don't copy from it.
- **[C]** chatelao/ttihp-fp8-mul `TANG_NANO_4K_GUIDE.md` + `tangnano4k.cst`: open-source flow and the bank-voltage pin table.
- **[P]** sipeed/TangNano-4K-example: plain FPGA demos only (LED, HDMI, camera). No MCU material.
- **[OURS]** `m3_blink/`: tested on hardware on 2026-12-03.

---

## 1. What a "normal MCU" needs, and where each piece comes from

| # | Component | What it is | Where we get it | Status |
|---|---|---|---|---|
| 1 | CPU core | Hard Cortex-M3 inside the GW1NSR-4C | `Gowin_EMPU_Top` IP (encrypted netlist), from `IDE\ipcore\gowin_empu_gw1ns4` | OURS ✔ |
| 2 | Clock | 27 MHz crystal on pin 45, optionally multiplied by the PLL | Direct 27 MHz [OURS]; `Gowin_PLLVR` up to 72 MHz [H] or 40 MHz [S] | 27 MHz ✔, PLL not tested |
| 3 | Reset | Active-low `reset_n`, from a button or tied high | Pin 15 (S2) [S][H][P] | OURS ✔ (LVCMOS18) |
| 4 | Program memory | 32 KB on-chip user flash at `0x0000_0000` | Linker `FLASH ORIGIN=0x0 LENGTH=0x8000` [S][H][OURS] | ✔ |
| 5 | Data memory | SRAM at `0x2000_0000`, size set by `NUM_BRAMS_n` (2–16 KB) | Linker `RAM ORIGIN=0x20000000 LENGTH=0x4000` [S][H][OURS] | ✔ 16 KB |
| 6 | Startup code | Vector table, `Reset_Handler`, copying .data and zeroing .bss | `startup_gw1ns4c.S` [S] or our `startup.c` | OURS ✔ |
| 7 | Device header | Peripheral structs and base addresses | `gw1ns4c.h` [S] (Gowin) or our `gowin_m3_min.h` | GPIO0 ✔ |
| 8 | GPIO | 16-bit GPIO0 (AHB) | `0x4001_0000` [S][OURS] | ✔ |
| 9 | UART ×2 | APB1 UART0/UART1 | `0x4000_4000` / `0x4000_5000` [S] | Header-confirmed, not yet run on our board |
| 10 | Timers ×2 | APB1 TIMER0/1 | `0x4000_0000` / `0x4000_1000` [S] | Header only |
| 11 | RTC, WDOG | APB1 | `0x4000_6000`, `0x4000_8000` [S] | Header only |
| 12 | Hard I2C, SPI masters | Inside EMPU (APB2 region) | I2C `0x4000_2000`, SPI `0x4000_2200` [S]; ports `mosi/miso/sclk/nss` [H] | Header only |
| 13 | SysTick, NVIC | Standard Cortex-M3 core peripherals | CMSIS `core_cm3.h` | SysTick ✔ |
| 14 | Custom peripherals | Your own FPGA logic on APB2 slots 1–12 | Base `0x4000_2400` + `0x100`×(n−1) [S] | Header-confirmed, untested |
| 15 | User interrupts | USER_INT0..5 from the FPGA to the NVIC | IRQ numbers in §4 [S] | Header only |
| 16 | Console | printf over UART0 to a USB-UART dongle | Pins in §5 | Needs a dongle |
| 17 | Toolchain | arm-none-eabi-gcc, `-mcpu=cortex-m3 -mthumb` | ST's GCC 14.3 [OURS]; GMD/Eclipse [S] | ✔ |
| 18 | Programmer | Bitstream + firmware in one step | `programmer_cli -r 30 --fsFile --mcuFile` [OURS]; the repos don't script this | ✔ |

So we already have a working "MCU": parts 1–8, 13, 17 and 18 are tested. The rest have Gowin's header values but have not been run on our board.

## 2. Memory map (Gowin `gw1ns4c.h`, quoted in [S])

```
0x0000_0000  FLASH   32 KB  (code + vector table)
0x2000_0000  SRAM    2–16 KB (NUM_BRAMS_n; we use 16 KB)
0x4000_0000  APB1:   TIMER0 +0x0000, TIMER1 +0x1000, UART0 +0x4000,
                     UART1 +0x5000, RTC +0x6000, WDOG +0x8000
0x4000_2000  APB2:   I2C +0x000, SPI +0x200,
                     APB2 MASTER1..12 = +0x400 .. +0xF00 (0x100 each)
0x4001_0000  AHB1:   GPIO0 +0x0000, SYSCTRL +0xF000
```

Header lines from [S] `SYSTEM/gw1ns4c.h`:
`#define APB2PERIPH_BASE (PERIPH_BASE + 0x02000)`,
`#define APB2MASTER1_BASE (APB2PERIPH_BASE + 0x400)` … `APB2MASTER12_BASE (APB2PERIPH_BASE + 0xF00)`.

This **matches the draft** in `custom_peripherals.md` (`0x4000_2400 + 0x100×(n−1)`). It is now "Gowin-header-confirmed". The last step is a hardware test that reads the I2CT ID register.

## 3. Things no repo answers (still open)

- **`master_prst` polarity and the APB2 port timing.** The EMPU netlist is encrypted in every repo, and no public example connects APB2. Test it ourselves: a tiny slot-1 peripheral with an ID register, reset handled both ways in simulation, then read on the board.
- **How the firmware is loaded.** No repo scripts it. Our `programmer_cli -r 30` route is the only automated one we know of.

## 4. Interrupt numbers (`IRQn` enum in [S] `gw1ns4c.h`; vector table = 16 + n)

| IRQn | Source | IRQn | Source |
|---|---|---|---|
| 0 | UART0 | 8 | TIMER0 |
| 1 | **USER_INT0** | 9 | TIMER1 |
| 2 | UART1 | 11 | I2C |
| 3 | **USER_INT1** | 12 | UART overflow |
| 4 | **USER_INT2** | 13 | **USER_INT4** |
| 5 | RTC | 14 | **USER_INT5** |
| 6 | PORT0 combined | 16–31 | PORT0_0 … PORT0_15 (per-pin GPIO) |
| 7 | **USER_INT3** | | |

The USER_INT numbers are not consecutive. Use the enum names, not literals, and copy this table into `gowin_m3_min.h` when lab P6 needs it.

## 5. Pins and I/O banks

Bank voltages come from [C] and agree with our CT1136 error on pin 15:

| Bank | VCCIO | Pins | Notes |
|---|---|---|---|
| 0/1 | **3.3 V** | 10, 39–46 | LED (10), clock (45). **Use these for 3.3 V parts such as the ADS1115.** |
| 2 | 2.5 V | 27–34 | Shared with the HDMI connector. Don't drive 3.3 V into them. |
| 3 | **1.8 V** | 13–23 | Buttons S1 = 14, S2 = 15, plus HyperRAM. LVCMOS18 only. |
| — | special | 1, 2, 47, 48 (SPI flash); 3, 4, 6, 7, 8 (JTAG); 9 (DONE) | Avoid these unless you turn on the dual-purpose pin options |

UART pin choices in the repos:
- [S]: TX = **44**, RX = **46** (both LVCMOS33). This is the best choice for the bootcamp. It's a clean 3.3 V bank and leaves JTAG alone.
- [H]: TX = 8, RX = 9 (the JTAG/DONE pins). It only works with the JTAG pin set to GPIO in the Gowin project options (`"JTAG" : false`). Putting JTAG pins to other use risks locking out the programmer, so **don't use this for participants**.
- [OURS] `tn4k_hello` and `m3_blink` use TX = 8. **Recommendation:** move to 44/46 so we get RX too (our pin-9 RX was dropped because of DONE).

Proposed bootcamp pin plan (3.3 V bank only):

| Signal | Pin |
|---|---|
| UART TX / RX | 44 / 46 |
| I2C SCL / SDA (ADS1115, open-drain + 2.2–4.7 kΩ pull-ups to 3.3 V) | 42 / 43 (proposed, VERIFY on schematic) |
| SPI SCK / MOSI / MISO / CS | 39 / 40 / 41 / spare (proposed) |
| LED | 10 |

Check the proposed pins against the Sipeed schematic (the `doc/` folder of [S] has a copy) before wiring.

## 6. Clock options

| Option | sys_clk | Source |
|---|---|---|
| Direct 27 MHz | 27 MHz | OURS ✔ (simplest, and gives exact NCO maths) |
| PLLVR IDIV=2, FBDIV=7, ODIV=16 | 27 × 8 / 3 = **72 MHz** | [H] (our calculation; the repo doesn't state it) |
| Two PLLs (24 → 160/40 MHz) | 40 MHz | [S] |

For timing labs, 27 MHz keeps the cycle↔ns conversions easy (37.04 ns per cycle). The `CLK_HZ` register lets the C code adapt if a group raises the clock.

## 7. What to reuse (and licensing)

- [S] says "Unlicense" in its README, so Gowin's **driver package** (`gw1ns4c.h`, `gw1ns4c_uart.c/h`, `gw1ns4c_gpio.c/h`, startup) can be studied freely. Those files themselves carry Gowin copyright headers, so **reference them; don't copy them into our public repo**. Participants get the same files from their own Gowin install or GMD.
- [H] has no license, so it's for reading only.
- Our own minimal `gowin_m3_min.h` stays the course baseline. We add the values from §2 and §4 to it as each lab needs them.

## 8. Actions this implies for the course

1. Add the UART1, TIMER0/1, APB2MASTERn and IRQn values to `m3_blink/fw/gowin_m3_min.h`, labelled "per Gowin gw1ns4c.h".
2. Move UART to pins 44/46 in `tn4k_hello` and `m3_blink`, and add RX back to the M3 design.
3. Lab P0 (new, 15 min): an APB2 slot-1 "ID register" peripheral. It closes the last open items (prst polarity, slot base) on real hardware.
4. Optional: a PLL lab (27 → 72 MHz) showing that `CLK_HZ` + ns→cycles in C keeps the I2C timing correct.
