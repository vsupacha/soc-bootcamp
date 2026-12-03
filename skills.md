---
name: tang-nano-4k-open-flow
description: Set up the open-source FPGA flow (Yosys, nextpnr-himbaechel, Apicula, programmed with Gowin programmer_cli or openFPGALoader) on Windows for the Sipeed Tang Nano 4K, then build, program and check the blink + UART "Hello" test design. Also covers the Cortex-M3 blink (m3_blink), built with Gowin EDA and arm-none-eabi-gcc, and the I2C timing tester with a golden ADS1115 model (i2c_tester). Use when a bootcamp participant is setting up a PC or has trouble detecting or programming the board.
---

# Tang Nano 4K: open-source FPGA flow setup (Windows)

This guide sets up a Windows PC for the FPGA bootcamp. By the end you will have built a design, loaded it onto the Tang Nano 4K and seen its LED blink. Everything was checked on real hardware on 2026-12-03.

**Time:** about 30 minutes. Most of it is downloading.
**You need:**
- A Windows 10 or 11 PC with about 4 GB of free disk space, and admin rights for installing Gowin EDA.
- A Tang Nano 4K and a USB-C **data** cable. Some cables only carry power.
- Optional: a 3.3 V USB-UART dongle, for reading the serial output.

| Step | Tool | What it does |
|---|---|---|
| Synthesis | Yosys (`yowasp-yosys`) | Turns Verilog into a netlist |
| Place and route | nextpnr-himbaechel (`yowasp-nextpnr-himbaechel-gowin`) | Places and routes the netlist on the GW1NSR-4C |
| Bitstream | Apicula (`gowin_pack`) | Writes the netlist out as `.fs` |
| Programming | Gowin `programmer_cli` (default) or openFPGALoader | Loads `.fs` into SRAM or flash over USB-JTAG |

The board's FPGA is the Gowin **GW1NSR-LV4CQN48PC7/I6** (family `GW1NS-4`, JTAG idcode `0x0100981b`), clocked from a 27 MHz crystal on pin 45.

---

## 1. Install the Python toolchain

You need Python 3.9 or later. Get it from python.org and tick "Add to PATH" in the installer.

> ⚠️ Create the virtual environment **outside** Dropbox, OneDrive and Google Drive. Cloud-sync clients lock files while `pip` is writing them, and the install fails with `WinError 32 ... being used by another process`. Your project files can stay in a synced folder.

In PowerShell, create the virtual environment:
```powershell
python -m venv $env:USERPROFILE\.venvs\fpga
```
Then install the tools into it:
```powershell
& $env:USERPROFILE\.venvs\fpga\Scripts\python.exe -m pip install yowasp-yosys yowasp-nextpnr-himbaechel-gowin apycula
```

These are WebAssembly builds, so there is no compiler to install. The first Yosys run prints "Preparing to run yowasp-yosys. This might take a while...". That only happens once.

Note: the nextpnr package is `yowasp-nextpnr-himbaechel-gowin`. A package named `yowasp-nextpnr-himbaechel` does not exist.

## 2. Install a programmer

**Default: Gowin Programmer.** It comes with Gowin EDA (Education edition) from gowinsemi.com, and the M3 labs need Gowin EDA anyway. It works with the board's **standard FTDI driver**, so there is no Zadig step. `build.ps1` uses `programmer_cli.exe` from it and expects Gowin under `D:\Gowin\Gowin_V1.9.11.03_Education_x64`. If yours is installed somewhere else, set `GOWIN_HOME`:
```powershell
$env:GOWIN_HOME = "C:\Gowin\Gowin_V1.9.11.03_Education_x64"
```

**Optional: OSS CAD Suite.** It provides openFPGALoader as an alternative programmer, plus `iverilog` for simulation.

1. Go to https://github.com/YosysHQ/oss-cad-suite-build/releases and download `oss-cad-suite-windows-x64-YYYYMMDD.tgz`, which is about 580 MB. The newest release sometimes has no Windows file yet; if so, take the one before it.
2. Extract it to `C:\` so you end up with `C:\oss-cad-suite`:
```powershell
tar -xzf $env:USERPROFILE\Downloads\oss-cad-suite-windows-x64-*.tgz -C C:\
```
3. Check that it runs:
```powershell
$env:PATH = "C:\oss-cad-suite\bin;C:\oss-cad-suite\lib;$env:PATH"; openFPGALoader --Version
```

> ⚠️ openFPGALoader needs `C:\oss-cad-suite\lib` on PATH. Without it, the program exits right away and prints nothing. `build.ps1` adds it for you.

OSS CAD Suite also includes `iverilog` and `vvp` for simulation.

## 3. USB driver

The board's USB-JTAG chip shows up as an **FTDI 0403:6010** device with two interfaces:

| Interface | Windows name | Gowin programmer (default) | openFPGALoader |
|---|---|---|---|
| 0 | USB Serial Converter A | FTDI driver (as installed) | **WinUSB** (Zadig) |
| 1 | USB Serial Converter B | FTDI driver (as installed) | leave as it is |

**With the default Gowin programmer, there is nothing to do.** Plug in the board and Windows installs FTDI's driver. Device Manager should show **USB Serial Converter A** and **USB Serial Converter B**.

**Only if you use openFPGALoader**, switch interface 0 to WinUSB with Zadig:

1. Plug in the board and download Zadig from https://zadig.akeo.ie.
2. Choose **Options → List All Devices**.
3. Select **USB Serial Converter A (Interface 0)**. Check the "(Interface 0)" suffix, because the two entries look almost the same.
4. Set the target driver to **WinUSB**, then click **Replace Driver**. Device Manager now lists it as "JTAG Debugger".
5. Replug the board.

> **To go back to the Gowin programmer:** in Device Manager, open the interface's properties and choose **Update driver → Browse my computer → Let me pick**. Pick **USB Serial Converter A** for interface 0 or **USB Serial Converter B** for interface 1. Then **replug the board**.

## 4. Check that the board is detected

With the Gowin programmer:
```powershell
& "$env:GOWIN_HOME\Programmer\bin\programmer_cli.exe" -d GW1NSR-4C -r 0
```
Expected: `ID Code is: 0x0100981B`.

If it crashes with `unknown encoding: utf-8:surrogateescape`, run this first. `build.ps1` does it for you.
```powershell
Remove-Item Env:PYTHONIOENCODING -ErrorAction SilentlyContinue
```

With openFPGALoader, the check is `openFPGALoader --detect -b tangnano4k`. Expected: `idcode 0x100981b`, `model GW1NSR-4C`.

## 5. Build and program the test design

Copy the `tn4k_hello/` folder. It contains `top.v`, `top.cst`, `tb.v`, `build.ps1` and `add_fs_header.ps1`.

> Gowin's programmer rejects Apicula's `.fs` as it is, with a bare `Error: Error found!`, because the file has no `//CheckSum` header. `build.ps1` runs `add_fs_header.ps1`, which reads Apicula's checksum from the bitstream footer and writes `top_gowin.fs` with the header added. Gowin's programmer loads that file. openFPGALoader uses `top.fs` directly.

```powershell
cd tn4k_hello
```
Build the design and load it into SRAM. SRAM is cleared at power-off, so this is safe for trying things out:
```powershell
.\build.ps1 -Sram
```
Write it to flash once it works. The design then stays after power-off:
```powershell
.\build.ps1 -Flash
```
Running `.\build.ps1` with no option only builds the bitstream. To program with openFPGALoader instead (needs WinUSB from step 3), add `-Programmer ofl`, for example `.\build.ps1 -Sram -Programmer ofl`.

If PowerShell refuses to run the script, run this first:
```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

Expected results:

| Check | Expected |
|---|---|
| Build | `Built top.fs (1167804 bytes)`, with max frequency around 240–250 MHz (it only needs 27 MHz) |
| SRAM load | Gowin: `Finished.` (user code `0x00003030` = the checksum). openFPGALoader: `Load SRAM: 100.00%` |
| Flash write | openFPGALoader: `CRC check: Success`. With the Gowin programmer (`-r 5`), flash writing hasn't been tested yet. |
| LED (pin 10) | Blinks twice a second (2 Hz) |
| TX (pin 8) | `Hello\r\n` about 3 times a second at 115200 8N1 |

### Manual commands (what `build.ps1` runs)
```powershell
yowasp-yosys -q -p "read_verilog top.v; synth_gowin -top top -json top.json"
yowasp-nextpnr-himbaechel-gowin --json top.json --write pnr.json --device GW1NSR-LV4CQN48PC7/I6 --vopt family=GW1NS-4 --vopt cst=top.cst
gowin_pack -d GW1NS-4 -o top.fs pnr.json
.\add_fs_header.ps1 -In top.fs -Out top_gowin.fs
programmer_cli -d GW1NSR-4C -r 2 --fsFile top_gowin.fs    # 2 = SRAM, 5 = embedded flash
```

### Optional: simulation
This should print `Hello<d><a>Hello<d><a>`:
```powershell
iverilog -o sim tb.v top.v; vvp -n sim
```

## 6. Read the UART output

The board's own serial port (interface 1, COMx) **does not** receive data from pin 8. Use an external 3.3 V USB-UART dongle:
- Connect Tang Nano 4K **pin 8** to **RX** on the dongle.
- Connect **GND** to **GND**.

Open the dongle's COM port at 115200 baud, 8N1, using PuTTY, Tera Term or the Arduino serial monitor. One bit should last 8.68 µs on a scope.

## 7. Change the design

- **LED rate:** in `top.v`, set `HALF = 27_000_000 / (2 × blink_Hz) − 1`. For example, 2 Hz gives `6_749_999` and 1 Hz gives `13_499_999`.
- **Baud rate:** set `INC = round(baud / 27e6 × 2^32)`. For 115200 this is `18325193`, with an error of about 4 ppm. A plain integer divider (234) would be about 0.16% off.
- **Pins:** edit `top.cst`. The pin names are `IO_LOC "<port>" <pin>;`.

After any change, run `.\build.ps1 -Sram` to rebuild and test.

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| `pip` fails with `WinError 32` | The virtual environment is inside a synced folder. Create it under `%USERPROFILE%\.venvs` as in step 1. |
| Gowin: `Error: Error found!` on SRAM Program | You loaded a `.fs` without the `//CheckSum` header. Use `top_gowin.fs`, which `build.ps1` makes. |
| Gowin: `Cable failed to open via the channel` | The FTDI channels are stuck "opened", often after driver changes. **Unplug and replug.** Check that both interfaces are USB Serial Converter A/B. |
| Gowin: crash with `unknown encoding: utf-8:surrogateescape` | Clear `PYTHONIOENCODING` (step 4). |
| openFPGALoader prints nothing and exits | `C:\oss-cad-suite\lib` is missing from PATH. |
| openFPGALoader: `usb_open() failed` | Interface 0 is on the FTDI driver. Use the Gowin programmer, or redo step 3. |
| openFPGALoader: `ftdi_usb_reset failed` | Seen on a board whose debugger reports serial `FACTORYAIOT_PRO`. Use the Gowin programmer. |
| Board not found at all | Use a data cable, try another USB port, check that Device Manager lists the board. |
| Wrong idcode or model | The board is not a Tang Nano 4K (it may be a 1K, 9K or 20K, which need a different `-b`). |
| LED doesn't change after a build | Check `.\build.ps1` reported no errors, then run `-Sram` again. |
| Flash write fails | Get SRAM loading working first, then try the other programmer. |
| Garbled serial text | Check the baud is 115200, the grounds are connected and the dongle is 3.3 V. |

## 9. Cortex-M3 blink (`m3_blink/`)

The GW1NSR-4C contains a **hard Cortex-M3**, built into the silicon. The open-source flow can't build its wrapper, so this part uses **Gowin EDA** for the FPGA side and **GCC** for the firmware.

> **Status (2026-12-03): works on hardware.** One script runs the whole flow (generate IP, build FPGA, build firmware, program), and the LED blinks at 2 Hz. The GUI isn't needed.

### What you design and what Gowin provides
| Part | Who provides it |
|---|---|
| M3 core, AHB bus matrix, APB bridge, flash, SRAM | Gowin_EMPU_M3 IP, generated for you |
| GPIO, UART, timers (ARM CMSDK designs) | Gowin_EMPU_M3 IP: you turn them on in the generator |
| Clock, reset and pin connections | You: `hw/top.v` and `hw/top.cst` |
| Custom peripheral (your own APB slave) | You, on the APB2 extension port (later labs) |
| Memory map | You: linker script `fw/gowin_m3.ld` (FLASH 0x00000000, SRAM 0x20000000) |
| Startup code and vector table | You: `fw/startup.c` |

A blink needs no AHB or APB logic from you.

### Extra tools
- **Gowin EDA** (Education edition) from gowinsemi.com. It includes the IP Core Generator and Gowin Programmer.
- **arm-none-eabi-gcc**: Arm GNU Toolchain from developer.arm.com, or the copy bundled with STM32CubeIDE or STM32Cube.

### Steps
1. **Tell the scripts where your tools are**, if they differ from the defaults:
   - `GOWIN_HOME` defaults to `D:\Gowin\Gowin_V1.9.11.03_Education_x64`.
   - `ARM_GCC_BIN` is the folder that contains `arm-none-eabi-gcc`.
```powershell
$env:GOWIN_HOME = "C:\Gowin\Gowin_V1.9.11.03_Education_x64"
```
```powershell
$env:ARM_GCC_BIN = "C:\path\to\arm-gnu-toolchain\bin"
```
2. **USB driver:** Gowin's programmer needs **FTDI's driver on both interfaces**. In Device Manager they show as **USB Serial Converter A** and **B**. If you used Zadig for openFPGALoader (step 3), switch both back. For each one, choose **Update driver → Browse my computer → Let me pick → USB Serial Converter A or B**, then **replug the board**.
3. **Run everything** from the `m3_blink` folder:
```powershell
.\run.ps1
```
   This runs four steps in order:
   1. `hw\gen_ip.ps1` writes the M3 IP settings. GPIO and UART0 are on and SRAM is 16 KB; the settings are at the top of the script.
   2. `gw_sh hw\build.tcl` synthesizes and places and routes the design, producing `hw\impl\pnr\m3_blink.fs`.
   3. `fw\build.ps1` builds the firmware, producing `blink.bin` (about 256 bytes).
   4. `programmer_cli -r 30` writes both files to flash and verifies them. It takes about 20 seconds.
4. After changing only the firmware:
```powershell
.\run.ps1 -Step fw
```
   This skips the 1–2 minute FPGA build.

GUI alternative: in Gowin Programmer, choose **MCU Mode → Firmware Erase, Program**, then select the `.fs` and `blink.bin`.

### Pitfalls found while setting this up
| Symptom | Fix |
|---|---|
| `can't find device: GW1NSR-LV4CQN48PC7/I6` | The Education edition only has **`GW1NSR-LV4CQN48PC6/I5`**. It's the same chip, and the bitstream works on the board. |
| `Bank 3 vccio(1.8) is locked` | Pin 15 (button) is in a **1.8 V** bank, so use `IO_TYPE=LVCMOS18`. |
| `location is a dedicated pin (DONE)` | Pin 9 is DONE. Use another pin for UART RX. |
| `programmer_cli` crashes with `unknown encoding: utf-8:surrogateescape` | Clear `PYTHONIOENCODING`. `run.ps1` does this for you. |
| `Cable failed to open via the channel` | The FTDI channels are stuck in an "opened" state, typically after driver changes. **Unplug and replug the board.** Also check that both interfaces are on FTDI's driver. |
| Zadig changed the wrong interface | Zadig lists Interface 0 and 1 with similar names. Check the "(Interface N)" suffix before replacing. |

### Expected result
| Check | Expected |
|---|---|
| LED (pin 10) | Blinks at 2 Hz, driven by GPIO0 bit 0 |
| UART0 TX (pin 8) | `Hello from M3` once per blink, 115200 8N1, read with an external dongle |

### Confirmed values
| Item | Value | Confirmed by |
|---|---|---|
| GPIO0 base | `0x40010000` | LED blinks on hardware |
| Flash / SRAM | 32 KB at `0x00000000` / 16 KB at `0x20000000` | Firmware runs |
| HCLK | 27 MHz (crystal, no PLL), `SYSTEM_CORE_CLOCK = 27000000` | 2 Hz blink rate matches |
| EMPU port names | `sys_clk`, `reset_n`, `gpioin`/`gpioout`/`gpioouten`, `uart0_txd`/`uart0_rxd` | Gowin's `gowin_empu_top.v` template |
| UART0 base | `0x40004000` | **Not yet checked** (needs an external dongle) |

### Lab tie-in
UART0's divider is a whole number: 27e6 / 115200 = 234, which makes the baud rate **+0.16%** off. The FPGA design's NCO is about **4 ppm** off. Measuring both bit times on a scope shows the difference.

## 10. I2C timing tester with a golden ADS1115 (`i2c_tester/`)

The FPGA acts as a **tester**. It runs an I2C transaction whose timing is set by registers (`t_low`, `t_high`, `t_su`, `t_smp`, `t_buf`) and checks the chip's answer. Sweeping one register measures one timing parameter of the chip. A **golden ADS1115 model** with adjustable timing (`tvd`, `tsu_min`) lives in the same FPGA, so the tester can be proven correct before a real chip is connected.

Simulate:
```powershell
.\build.ps1 -Sim
```
Build and load into SRAM:
```powershell
.\build.ps1 -Sram
```
Run both from the `i2c_tester` folder.

| Check | Expected |
|---|---|
| Simulation | `Result: 0 unexpected result(s)`. The tVD sweep recovers 0/10/20/40/80 cycles after a fixed 5-cycle calibration offset, and the setup sweep recovers `tsu_min` exactly. |
| LED | Slow blink (~1.2 s period) means the on-chip sweep is sane. Fast blink means something is wrong. |
| UART, pin 8 (dongle) | One shmoo row per model delay: `tvd=08 .............######…`. The pass edge moves right with tvd. |

Lab points:
- **Self-calibration:** with the model's tvd at 0, the first passing sample point (5 cycles) is the tester's own latency. Subtract it from every measurement.
- **Resolution:** one step is 37 ns at 27 MHz. That's fine for tVD (spec ~900 ns) but coarse for setup (spec ~100 ns). For finer steps, run the tester from a PLL clock.
- **Real chip:** open-drain pins in a 3.3 V bank, external pull-ups, and a scope check of the rise time first. See `i2c_tester/README.md`.

## Notes for instructors

- Doing steps 1–2 before the session saves a lot of time, because of the 580 MB download. You can prepare one `C:\oss-cad-suite` folder and copy it to each PC.
- With the default Gowin programmer, no driver changes are needed. Zadig (step 3) is only for PCs that use openFPGALoader, and it needs admin rights.
- The Cortex-M3 hard core is not supported by the open flow. The M3 labs (section 9) use Gowin's tools, which need the **FTDI driver**. openFPGALoader needs **WinUSB**. Choose one programmer per PC to avoid switching drivers back and forth. Gowin's `programmer_cli` can also load plain FPGA designs: use operation 2 for SRAM or 5 for flash, with `--fsFile`. That means FTDI drivers everywhere and no Zadig is a workable choice for the whole bootcamp.
- After any driver change, have participants **replug the board** before programming.
- Installing Gowin EDA and an ARM GCC toolchain ahead of time also saves session time.
