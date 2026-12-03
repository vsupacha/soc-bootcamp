# i2c_tester: FPGA as an I2C timing tester (golden ADS1115 model)

The FPGA runs a fixed I2C transaction with **timing set by registers**, then checks whether the chip answered correctly. Sweeping one register while keeping the others fixed measures a timing parameter of the chip. This first version tests a **golden ADS1115 model** inside the same FPGA, so the tester can be validated before a real chip is connected.

```
            timing registers (t_low, t_high, t_su, t_smp, t_buf)
                          │
 [sweep controller] ─► [i2c_tester] ══ SCL/SDA (open-drain, wired-AND) ══ [ads1115_model]
        │                  │ pass / nack / rdata                              ▲ tvd, tsu_min
        ▼                  ▼                                                  │ ("chip" timing)
   [uart_tx] ─► pin 8   LED pin 10
```

## Blocks

| File | Block | Key registers / ports |
|---|---|---|
| `rtl/i2c_tester.v` | I2C master that acts as a tester | `t_low`, `t_high` (SCL timing), `t_su` (SDA setup before SCL rises), `t_smp` (read sample point after SCL falls), `t_buf`; mode 0 = read register, mode 1 = write then read back; outputs `pass`, `nack`, `rdata` |
| `rtl/ads1115_model.v` | Golden ADS1115 (I2C slave) | Address 0x48, registers 0–3 with reset values 0x8583 / 0x8000 / 0x7FFF; adjustable `tvd` (output valid delay) and `tsu_min` (required setup) |
| `rtl/uart_tx.v` | UART TX, NCO baud generator | `INC` = baud / f_clk × 2³² |
| `rtl/top.v` | Board top level: sweep plus report | 8 rows (model tvd = 0, 8 … 56) × 96 columns (t_smp = 0 … 95) |

All times are in clock cycles: 27 MHz, so **1 cycle = 37 ns**. At 100 kHz SCL, `t_low = t_high = 135`.

## Results

### Simulation (`.\build.ps1 -Sim`): 0 unexpected results
**Functional:**
- reads 0x8583, 0x8000, 0x7FFF and the conversion value
- write 0x4483 to config, then read back 0xC483 (OS bit reads 1)
- wrong address → NACK

**tVD measurement:** the first passing sample point is the model's tvd + 5 cycles at every setting.

| Model tvd (cycles) | 0 | 10 | 20 | 40 | 80 |
|---|---|---|---|---|---|
| First passing t_smp | 5 | 15 | 25 | 45 | 85 |
| Measured tvd (after −5 calibration) | 0 | 10 | 20 | 40 | 80 |

The fixed **5-cycle offset** is the tester's own delay: 2-FF synchronizers on both sides plus edge detection. Measuring it with tvd = 0 is the **self-calibration** step. Every real-chip measurement must subtract it.

**Setup measurement:** the minimum passing `t_su` equals the model's `tsu_min` (1, 10 and 25 cycles), with no offset, because both sides see SCL and SDA through the same synchronizer delay.

### Hardware (Tang Nano 4K, SRAM): confirmed 2026-12-03
The LED blinks slowly, so the on-chip sweep is sane: every row fails at t_smp = 0 and passes at 95. The UART text hasn't been checked yet because there's no dongle.

`.\build.ps1 -Sram` loads the design. Every ~1.5 s it prints this sweep on **pin 8** (115200 8N1). You need an external 3.3 V USB-UART dongle (pin 8 → RX, GND → GND) to see it.
```
tvd=00 .....#########################…
tvd=08 .............#################…
tvd=10 .....................#########…      (tvd in hex: 0x10 = 16 cycles)
```
**LED:**
- **Slow blink (~1.2 s period):** every row fails at t_smp = 0 and passes at t_smp = 95, so the sweep is sane.
- **Fast blink:** something is wrong, or the first sweep hasn't finished yet (~0.3 s).

## Next step: the real ADS1115
1. Route SCL and SDA to two pins in a **3.3 V bank** as open-drain (`assign sda_pin = sda_low ? 1'b0 : 1'bz;`). Add external pull-ups, about 2.2 kΩ for 100–400 kHz.
2. Wire the ADS1115 with VDD 3.3 V and ADDR to GND (address 0x48). Keep the model in the design for A/B comparison.
3. Run the same sweep:
   - The **tVD row** gives the chip's data-valid time: first pass minus 5 cycles, times 37 ns. Compare it with the datasheet maximum (~0.9 µs in fast mode).
   - The **t_su sweep** (mode 1) finds the chip's setup requirement at 37 ns resolution. Use a PLL clock for finer steps.
4. Measure the bus rise time on a scope first. Slow edges from weak pull-ups shift every result.
