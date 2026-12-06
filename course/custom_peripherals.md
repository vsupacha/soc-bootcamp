# Module: Custom peripherals, from FPGA register to C driver

**Status:** draft, 2026-12-03 (addresses cross-checked 2026-12-04, see `mcu_components.md`). Hardware facts marked **VERIFY** have not been checked on the board yet.
**Board:** Tang Nano 4K (GW1NSR-4C: hard Cortex-M3 plus FPGA fabric).
**Key example:** the I2C timing tester (`i2c_tester/`) turned into a CPU peripheral whose timing parameters C code sets through the memory map.

---

## 1. Learning goals

By the end, a participant can:
1. Explain how a CPU reaches FPGA logic: **bus → address decoder → registers → logic**.
2. Write a **register map** (the spec) for a custom peripheral, with every tunable parameter as a register field.
3. Read and check a bus wrapper (APB slave) that the AI assistant generates from that register map.
4. Write a layered **C driver**: register header, then low-level functions, then the application.
5. Verify in order: **bus-level simulation → firmware on hardware → measurement**.
6. Explain why the same register map and driver work with a **soft core** (for example PicoRV32) after changing only the bus wrapper and base address.

Core idea, repeated from the FPGA labs: **a parameter is a register.** In the fabric-only labs the register was a constant or a switch. Here C code writes it.

---

## 2. The big picture

```
 C code                    CPU (hard M3 or soft core)
  I2CT->T_LOW = 135;   →   store to 0x4000_2418 (example)
                              │
                       ┌──────▼──────────────────────────── memory map ──┐
                       │ 0x0000_0000  Flash (code)                       │
                       │ 0x2000_0000  SRAM (data, stack)                 │
                       │ 0x4000_xxxx  Built-in peripherals (APB1, AHB)   │
                       │ 0x4000_2400  APB2 extension slots → FPGA fabric │  VERIFY
                       └──────┬──────────────────────────────────────────┘
                              │ APB: PSEL, PENABLE, PWRITE, PADDR, PWDATA → PRDATA
                       ┌──────▼──────────┐
                       │ APB slave       │  address decode + registers
                       │ (bus wrapper)   │
                       └──────┬──────────┘
                              │ plain wires: t_low, t_high, go, pass, rdata ...
                       ┌──────▼──────────┐      SCL/SDA
                       │ i2c_tester core │ ═════════════ chip under test (ADS1115)
                       └─────────────────┘
```

Three layers, each with one job:

| Layer | Job | Who writes it |
|---|---|---|
| **Core logic** (`i2c_tester.v`) | Does the work. Has plain input and output ports and knows nothing about buses. | Already exists (fabric labs) |
| **Bus wrapper** (`i2ct_apb.v`) | Turns bus reads and writes into register values on the core's ports | the AI assistant, from the register map |
| **C driver** (`i2ct.h`, `i2ct.c`) | Turns "measure tVD" into register writes and reads | the AI assistant, from the register map. Participants check it. |

The **register map is the contract** between the three layers. Participants write it; everything else can be generated from it.

---

## 3. Memory map on the Tang Nano 4K

| Region | Address | Notes |
|---|---|---|
| Flash (M3 code) | `0x0000_0000`, 32 KB | Confirmed (m3_blink runs) |
| SRAM | `0x2000_0000`, 2–16 KB | Set by `NUM_BRAMS_n` in `config.v`. Confirmed at 16 KB. |
| GPIO0 (AHB) | `0x4001_0000` | Confirmed (LED blinks) |
| UART0 (APB1) | `0x4000_4000` | Matches Gowin `gw1ns4c.h` (see `mcu_components.md`); output not yet seen (needs a USB-UART dongle) |
| APB2 extension, slots 1–12 | `0x4000_2400` + 0x100 × (n−1) | Matches Gowin `gw1ns4c.h` (`APB2MASTER1_BASE` = APB2 base + 0x400). Not yet tested on hardware. Each slot has 256 bytes (`master_paddr[7:0]`), which is 64 word registers. |
| SysTick, NVIC | `0xE000_E000` | Fixed by ARM |

To enable APB2 slot 1, add two defines in `m3_blink/hw/gen_ip.ps1`:
```powershell
$features = @('GOWIN_GPIO_SUPPORT', 'GOWIN_UART0_SUPPORT', 'GOWIN_APB2_SUPPORT', 'GOWIN_APB2_M1_SUPPORT')
```
The EMPU then exposes these ports (names from Gowin's `gowin_empu_top.v`):

| Port | Direction | Meaning |
|---|---|---|
| `master_pclk`, `master_prst` | out | APB clock and reset. **VERIFY** the reset polarity. |
| `master_psel1` | out | Slot 1 selected |
| `master_penable` | out | Second (access) cycle of a transfer |
| `master_pwrite` | out | 1 = write, 0 = read |
| `master_paddr[7:0]` | out | Byte address inside the slot |
| `master_pwdata[31:0]`, `master_pstrb[3:0]` | out | Write data, byte enables |
| `master_prdata1[31:0]` | in | Read data |
| `master_pready1`, `master_pslverr1` | in | Tie to 1 (no wait states) and 0 (no error) |

User interrupts `USER_INT_0..5` (enable `GOWIN_INT0_SUPPORT`) let the peripheral interrupt the CPU. Per Gowin `gw1ns4c.h`, the IRQn values are USER_INT0..5 = 1, 3, 4, 7, 13, 14. They are not consecutive, so use the enum names (full table in `mcu_components.md` §4).

---

## 4. APB in ten minutes (read-level)

Every transfer takes two clock cycles: **setup** (PSEL = 1, PENABLE = 0), then **access** (PSEL = 1, PENABLE = 1).

```
PCLK     _/‾\_/‾\_/‾\_/‾\_
PSEL     ___/‾‾‾‾‾‾‾\_____
PENABLE  _______/‾‾‾\_____
PWRITE   ___/‾‾‾‾‾‾‾\_____      write: register updates at the end of the access cycle
PADDR    ---< 0x18  >-----
PWDATA   ---< 135   >-----
```
- **Write:** the slave stores PWDATA when `PSEL & PENABLE & PWRITE`.
- **Read:** the slave drives PRDATA from PADDR while PSEL is high, and the CPU takes it at the end of the access cycle.

What participants check in generated code is short:
1. Writes happen only on `psel & penable & pwrite`.
2. The register offsets in the `case (paddr)` match the register map.
3. Reset values match the register map.
4. Read-only registers ignore writes. Write-1-to-clear bits clear only the bits written as 1.

---

## 5. Writing the register map (the participant's spec)

Rules that make drivers simple:
1. **ID register at offset 0x00**, a fixed constant. The driver reads it first to check that the bitstream matches the firmware.
2. **One parameter per register, in physical units of clock cycles.** Add a read-only `CLK_HZ` so C code can convert ns to cycles.
3. **A GO bit that clears itself.** Writing 1 starts the core, and the bit reads back as 0.
4. **Sticky status bits with write-1-to-clear** (DONE, error flags), so the CPU can't miss a one-cycle event.
5. **Reset values = safe defaults** (for example 100 kHz timing), so the peripheral works even before the driver sets anything.
6. **Parameters change only while BUSY = 0.** The driver enforces this. The hardware can also ignore writes while busy.

### Example: I2C tester peripheral (`I2CT`), APB2 slot 1

| Offset | Name | Access | Reset | Fields |
|---|---|---|---|---|
| 0x00 | ID | RO | `0x4932_4354` ("I2CT") | |
| 0x04 | CTRL | RW | 0 | [0] GO (self-clearing), [1] MODE (0 read, 1 write+readback), [8] IRQ_EN |
| 0x08 | STATUS | RO / W1C | 0 | [0] BUSY (RO), [1] DONE (W1C), [2] PASS, [3] NACK |
| 0x0C | TARGET | RW | 0x148 | [6:0] ADDR (0x48), [9:8] PTR (1) |
| 0x10 | WDATA | RW | 0 | [15:0] |
| 0x14 | EXPECTED | RW | 0x8583 | [15:0] |
| 0x18 | T_LOW | RW | 135 | [15:0] SCL low, cycles |
| 0x1C | T_HIGH | RW | 135 | [15:0] SCL high, cycles |
| 0x20 | T_SU | RW | 40 | [15:0] SDA setup before SCL rises |
| 0x24 | T_SMP | RW | 100 | [15:0] read sample point after SCL falls |
| 0x28 | T_BUF | RW | 135 | [15:0] bus free after STOP |
| 0x2C | RDATA | RO | 0 | [15:0] last word read |
| 0x30 | STRETCH | RO | 0 | [15:0] clock-stretch cycles |
| 0x34 | MODEL_TVD | RW | 0 | Golden model: output delay (lab only) |
| 0x38 | MODEL_TSU | RW | 0 | Golden model: setup requirement (lab only) |
| 0x3C | CLK_HZ | RO | 27 000 000 | Tester clock frequency |

Each `T_*` register is exactly a port of `i2c_tester.v`, so the wrapper is mechanical.

---

## 6. Bus wrapper (generated; participants read it)

```verilog
module i2ct_apb (
    input  wire        pclk, prst_n,
    input  wire        psel, penable, pwrite,
    input  wire [7:0]  paddr,
    input  wire [31:0] pwdata,
    output reg  [31:0] prdata,
    output wire        pready, pslverr,
    output wire        scl_low, sda_low,      // to pins or the internal bus
    input  wire        scl_in, sda_in,
    output wire        irq
);
    assign pready = 1'b1;  assign pslverr = 1'b0;
    wire wr = psel & penable & pwrite;

    reg [15:0] t_low = 135, t_high = 135, t_su = 40, t_smp = 100, t_buf = 135;
    reg [15:0] wdata = 0, expected = 16'h8583;
    reg [6:0]  addr = 7'h48;  reg [1:0] ptr = 2'd1;
    reg        mode = 0, irq_en = 0, go = 0, done_f = 0;
    wire       busy, done, pass, nack;  wire [15:0] rdata, stretch;

    always @(posedge pclk) begin
        go <= 1'b0;                                          // GO is a 1-cycle pulse
        if (done) done_f <= 1'b1;                            // sticky DONE
        if (wr) case (paddr)
            8'h04: begin go <= pwdata[0] & ~busy; mode <= pwdata[1]; irq_en <= pwdata[8]; end
            8'h08: if (pwdata[1]) done_f <= 1'b0;            // W1C
            8'h0C: begin addr <= pwdata[6:0]; ptr <= pwdata[9:8]; end
            8'h10: wdata    <= pwdata[15:0];
            8'h14: expected <= pwdata[15:0];
            8'h18: t_low    <= pwdata[15:0];
            8'h1C: t_high   <= pwdata[15:0];
            8'h20: t_su     <= pwdata[15:0];
            8'h24: t_smp    <= pwdata[15:0];
            8'h28: t_buf    <= pwdata[15:0];
            default: ;
        endcase
    end

    always @* case (paddr)
        8'h00: prdata = 32'h4932_4354;
        8'h04: prdata = {23'd0, irq_en, 6'd0, mode, 1'b0};
        8'h08: prdata = {28'd0, nack, pass, done_f, busy};
        8'h0C: prdata = {22'd0, ptr, 1'b0, addr};
        8'h18: prdata = {16'd0, t_low};
        // ... one line per register ...
        8'h2C: prdata = {16'd0, rdata};
        8'h3C: prdata = 32'd27_000_000;
        default: prdata = 32'd0;
    endcase
    assign irq = irq_en & done_f;

    i2c_tester u_core (.clk(pclk), .rst(~prst_n), .go(go), .mode(mode), .addr(addr), .ptr(ptr),
        .wdata(wdata), .expected(expected), .t_low(t_low), .t_high(t_high), .t_su(t_su),
        .t_smp(t_smp), .t_buf(t_buf), .scl_in(scl_in), .sda_in(sda_in),
        .scl_low(scl_low), .sda_low(sda_low), .busy(busy), .done(done), .pass(pass),
        .nack(nack), .rdata(rdata), .stretch_cycles(stretch));
endmodule
```
Teaching points:
- **Single clock domain:** the core runs on PCLK, so no clock crossing is needed. If the core moves to a faster PLL clock for finer timing steps, the parameters are still safe, because they only change while idle. GO and DONE then need pulse synchronizers. Give those as a library block; participants don't design them.
- **`go <= pwdata[0] & ~busy`:** the hardware refuses to restart while busy. It's a one-line safety check.

---

## 7. C driver, in three layers

### 7.1 Register header: a 1:1 copy of the register map
```c
// i2ct_regs.h
#include <stdint.h>
#include <stddef.h>

typedef struct {
    volatile const uint32_t ID;        // 0x00
    volatile uint32_t CTRL;            // 0x04
    volatile uint32_t STATUS;          // 0x08
    volatile uint32_t TARGET;          // 0x0C
    volatile uint32_t WDATA;           // 0x10
    volatile uint32_t EXPECTED;        // 0x14
    volatile uint32_t T_LOW;           // 0x18
    volatile uint32_t T_HIGH;          // 0x1C
    volatile uint32_t T_SU;            // 0x20
    volatile uint32_t T_SMP;           // 0x24
    volatile uint32_t T_BUF;           // 0x28
    volatile const uint32_t RDATA;     // 0x2C
    volatile const uint32_t STRETCH;   // 0x30
    volatile uint32_t MODEL_TVD;       // 0x34
    volatile uint32_t MODEL_TSU;       // 0x38
    volatile const uint32_t CLK_HZ;    // 0x3C
} I2CT_TypeDef;

_Static_assert(offsetof(I2CT_TypeDef, CLK_HZ) == 0x3C, "I2CT register map mismatch");

#define APB2_SLOT(n)   (0x40002400UL + 0x100UL * ((n) - 1))   /* = APB2MASTERn_BASE in gw1ns4c.h */
#define I2CT           ((I2CT_TypeDef *) APB2_SLOT(1))
#define I2CT_ID_VALUE  0x49324354UL

#define I2CT_CTRL_GO      (1u << 0)
#define I2CT_CTRL_MODE_WR (1u << 1)
#define I2CT_ST_BUSY      (1u << 0)
#define I2CT_ST_DONE      (1u << 1)
#define I2CT_ST_PASS      (1u << 2)
#define I2CT_ST_NACK      (1u << 3)
```
- **`volatile`** stops the compiler from caching or removing register accesses. Without it, a polling loop can become an infinite loop.
- **`_Static_assert`** fails the build if the struct drifts away from the register map.

### 7.2 Low-level driver: physical units in, cycles out
```c
// i2ct.c
#include "i2ct_regs.h"

typedef struct { uint32_t low_ns, high_ns, su_ns, smp_ns, buf_ns; } i2ct_timing_t;

static uint32_t ns_to_cyc(uint32_t ns) {           // round to nearest clock cycle
    return (uint32_t)(((uint64_t)ns * I2CT->CLK_HZ + 500000000u) / 1000000000u);
}

int i2ct_init(void) {
    return (I2CT->ID == I2CT_ID_VALUE) ? 0 : -1;   // wrong bitstream -> stop early
}

void i2ct_set_timing(const i2ct_timing_t *t) {
    while (I2CT->STATUS & I2CT_ST_BUSY) { }         // only change while idle
    I2CT->T_LOW  = ns_to_cyc(t->low_ns);
    I2CT->T_HIGH = ns_to_cyc(t->high_ns);
    I2CT->T_SU   = ns_to_cyc(t->su_ns);
    I2CT->T_SMP  = ns_to_cyc(t->smp_ns);
    I2CT->T_BUF  = ns_to_cyc(t->buf_ns);
}

/* Run one transaction. Returns 1 = pass, 0 = fail, -1 = timeout. */
int i2ct_run(int write, uint8_t addr, uint8_t ptr, uint16_t wdata, uint16_t expected) {
    I2CT->TARGET   = (uint32_t)addr | ((uint32_t)ptr << 8);
    I2CT->WDATA    = wdata;
    I2CT->EXPECTED = expected;
    I2CT->STATUS   = I2CT_ST_DONE;                   // clear the old DONE (W1C)
    I2CT->CTRL     = I2CT_CTRL_GO | (write ? I2CT_CTRL_MODE_WR : 0);
    for (uint32_t n = 0; n < 1000000u; n++) {        // ~ tens of ms at 27 MHz
        uint32_t s = I2CT->STATUS;
        if (s & I2CT_ST_DONE) return (s & I2CT_ST_PASS) ? 1 : 0;
    }
    return -1;
}
```

### 7.3 Application: the shmoo sweep is now C code
```c
// main.c (excerpt) - sweep the sample point, print one shmoo row per model delay
for (uint32_t tvd = 0; tvd <= 56; tvd += 8) {
    I2CT->MODEL_TVD = tvd;
    printf("tvd=%3lu ", (unsigned long)tvd);
    int first = -1;
    for (uint32_t smp = 0; smp < 96; smp++) {
        I2CT->T_SMP = smp;                            // the parameter is a register
        int ok = i2ct_run(0, 0x48, 1, 0, 0x8583);
        putchar(ok == 1 ? '#' : '.');
        if (ok == 1 && first < 0) first = (int)smp;
    }
    printf("  first=%d -> tVD=%ld ns\r\n", first, (long)(first - 5) * 37);  // minus self-calibration
}
```
Compare this with `i2c_tester/rtl/top.v`. The sweep controller, the hex printing and the UART state machine (about 100 lines of Verilog) become a dozen lines of C. **That is the reason to couple the logic with a CPU:** timing-critical work stays in the fabric, and experiment control moves to software.

---

## 8. Verification order

| Step | What | How |
|---|---|---|
| 1 | Core alone | Existing `i2c_tester/sim/tb.v` (done: 0 unexpected results) |
| 2 | **Bus wrapper alone** | Testbench with `apb_write(addr, data)` and `apb_read(addr)` tasks. Check the ID, reset values, GO self-clear, W1C, and that a full transaction run through the registers passes. |
| 3 | Header against wrapper | `_Static_assert` on offsets; the driver's `i2ct_init()` checks the ID on hardware |
| 4 | Firmware on hardware with the golden model | Same shmoo as the fabric-only version. Bit-identical results prove the CPU path. |
| 5 | Real chip | Move SCL and SDA to pins (open-drain, 3.3 V bank, pull-ups) |

Step 2 is the one most often skipped, and it's the one that catches swapped offsets and wrong reset values before any C code exists.

---

## 9. Lab sequence

| Lab | Peripheral | Registers | C code does |
|---|---|---|---|
| P1 | **Blink peripheral** | ID, HALF (toggle period in cycles), CTRL.EN | Changes the blink rate from C. The tn4k_hello counter becomes a register. |
| P2 | **NCO UART TX** | ID, INC (baud NCO), DATA, STATUS.BUSY | Sends text, then **offsets INC by ±ppm**: clock uncertainty set from C |
| P3 | **UART RX with its own NCO** | ID, INC, DATA, STATUS (RXNE, FERR) | Loopback P2 → P3 and sweeps the offset to measure the error rate. Gives the receiver's tolerance curve. |
| P4 | **I2C tester + golden ADS1115** | Section 5 table | The shmoo sweep in C, with self-calibration |
| P5 | **I2C tester on a real ADS1115** | Same | tVD and setup measured against the datasheet |
| P6 | Interrupts | IRQ_EN, USER_INT_0 | Replaces polling with an interrupt service routine; compares CPU load |

Every lab keeps the same three files: **register map (participant) → wrapper + header + driver (the AI assistant) → checklist review + test (participant)**.

---

## 10. Working with the AI assistant: prompt template

> Here is the register map for peripheral `<NAME>` on APB2 slot `<n>` of the Gowin EMPU (GW1NSR-4C). Ports: `master_psel<n>`, `master_penable`, `master_pwrite`, `master_paddr[7:0]`, `master_pwdata[31:0]`, `master_prdata<n>`, `master_pready<n>`, `master_pslverr<n>`.
> `<register table>`
> The core module is `<core.v>` with these ports: `<ports>`.
> Generate: (1) an APB slave wrapper in Verilog-2001; (2) an Icarus testbench using apb_write and apb_read tasks that checks the ID, every reset value, GO self-clear and W1C; (3) a C header with a volatile struct and `_Static_assert` on the last offset; (4) a C driver with init (ID check), set-parameters (only while idle) and run-with-timeout.

Review checklist for the participant (5 minutes):
- [ ] Every offset in the Verilog `case` and the C struct matches the table.
- [ ] Every reset value matches the table.
- [ ] Writes happen only on `psel & penable & pwrite`.
- [ ] Read-only registers have no write branch.
- [ ] W1C clears only the bits written as 1.
- [ ] Every C register field is `volatile`.
- [ ] Polling loops have timeouts.
- [ ] Time conversions use `CLK_HZ`, not a hard-coded 27 MHz.

---

## 11. Soft-core variant: same contract, different bus

The Gowin install includes a **PicoRV32** RISC-V soft-core IP (`IDE/ipcore/GowinPicoRV32`). With a soft core:
- Only the **bus wrapper** changes, to match the soft core's bus.
- The **base address** changes, to wherever that core's memory map places the slot.
- The **register map, the core logic and almost all of the C driver stay the same.**

That makes a good closing exercise: participants port P4 to the soft core and confirm the shmoo is identical. It shows the register map is the stable interface. (Hard M3 versus soft core trade-offs: the soft core uses FPGA LUTs and its speed depends on the design; the hard M3 uses no fabric but has a fixed peripheral set.)

---

## 12. Pitfalls to teach explicitly

| Pitfall | Symptom | Fix |
|---|---|---|
| Byte vs word offsets | Register 0x04 writes land in 0x10 | PADDR is a byte address; registers sit at multiples of 4 |
| Missing `volatile` | The polling loop never ends at `-O2` | `volatile` on every register |
| Changing parameters mid-transaction | One corrupted measurement point | Change only while BUSY = 0 (driver plus hardware guard) |
| Missing the DONE pulse | A random timeout | Sticky DONE with W1C |
| Reading a W1C register to clear it | The flag never clears | Write 1 to the bit; reading has no side effect |
| Bitstream/firmware mismatch | Strange values everywhere | ID register checked in `init()` |
| Hard-coded clock | Times off by a factor after a PLL change | `CLK_HZ` register |
| Wrong APB2 base address | Bus fault or reads of 0 | **VERIFY** in the Gowin EMPU documentation; read the ID register first |

---

## 13. Open items before teaching
1. **VERIFY** on hardware: the APB2 slot base (Gowin's header gives `0x4000_2400`), the `master_prst` polarity (no public source shows it, because the EMPU is encrypted) and UART0 output. One small firmware test that reads the ID register in slot 1 settles the first two. The IRQ numbers are now taken from Gowin's header.
2. Choose `printf` over UART0 or a minimal `uart_puts`. Both need the external USB-UART dongle (pin 8).
3. Build P1 (blink peripheral) first, end to end, to prove the APB2 path before P4.
