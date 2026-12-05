# m3_blink: Cortex-M3 blink on the Tang Nano 4K

The hard Cortex-M3 inside the GW1NSR-4C blinks the LED at 2 Hz and prints `Hello from M3` on UART0 at 115200 baud.

**Status (2026-12-03): working on hardware.** `run.ps1` generated the IP, built the FPGA bitstream with gw_sh and built the firmware with GCC. Gowin `programmer_cli` then flashed both files and verified them. The LED blinks at 2 Hz, which confirms that GPIO0 is at `0x40010000` and that the flash and SRAM map is right. UART0 output (`0x40004000`) has not been checked yet, because that needs an external dongle.

## Automated flow (no GUI)

```powershell
.\run.ps1
```
1. `hw\gen_ip.ps1` generates the M3 IP by copying Gowin's templates and writing `config.v` and `gowin_empu_name.v`.
2. `gw_sh hw\build.tcl` builds the FPGA bitstream `hw\impl\pnr\m3_blink.fs`.
3. `fw\build.ps1` builds the firmware `blink.bin`.
4. Gowin `programmer_cli -d GW1NSR-4C -r 30 --fsFile <fs> --mcuFile fw\blink.bin` writes both files to flash and verifies them ("Firmware Erase, Program, Verify"). It needs **FTDI's driver on both interfaces**, so no Zadig. With `-Programmer ofl`, the script uses `openFPGALoader --mcufw` instead, which needs WinUSB on interface 0.

Options:
- `-Step fw`: firmware only.
- `-NoProgram`: build only.
- `-Watch COMx`: read the UART after programming.

Tool paths can be overridden with the environment variables `GOWIN_HOME`, `OSS_CAD` and `ARM_GCC_BIN`.

Things learned while automating:
- The Education edition only includes the **C6/I5** speed grade (`GW1NSR-LV4CQN48PC6/I5`). It's the same chip as the board's C7/I6.
- Pin 15 (the reset button) is in bank 3, which runs at **1.8 V**, so it needs `LVCMOS18`.
- Pin 9 is the dedicated **DONE** pin, so UART RX needs another pin.
- The EMPU port names are confirmed from Gowin's `gowin_empu_top.v`.
- `programmer_cli.exe` crashes if `PYTHONIOENCODING=utf-8:surrogateescape` is set. `run.ps1` clears it.
- `Cable failed to open via the channel` means the FTDI channels are stuck in an "opened" state, typically after driver changes. **Unplug and replug the board** to clear it.
- Zadig can put a driver on the wrong interface. If programming fails after using it, check that both interfaces show as **USB Serial Converter A/B** in Device Manager.

```
m3_blink/
├── hw/                 FPGA side (Gowin EDA project sources)
│   ├── top.v           Instantiates Gowin_EMPU_Top and wires clock, reset, LED and UART
│   └── top.cst         Pins: clk 45, rst_n 15, led 10, uart_tx 8, uart_rx 9
└── fw/                 Firmware (arm-none-eabi-gcc)
    ├── gowin_m3_min.h  Minimal register map (CMSDK GPIO/UART, SysTick). Swap for GOWIN_M3.h from the SDK.
    ├── gowin_m3.ld     Memory map: FLASH 0x00000000 (32K), SRAM 0x20000000 (16K)
    ├── startup.c       Vector table and .data/.bss setup
    ├── main.c          SysTick 1 ms, GPIO0 bit 0 toggle, UART0 TX
    ├── Makefile        Build with make
    └── build.ps1       The same build without make
```

## Why there is no AHB or APB code here

The Gowin_EMPU_M3 IP already contains the Cortex-M3, the AHB bus matrix, the APB bridge, flash and SRAM, and the CMSDK peripherals (GPIO, UART, timers). For a blink, the FPGA top level only connects clock, reset and pins. You write your own APB slave only for a **custom** peripheral, on the APB2 extension port. That is the planned next lab.

## 1. Hardware (Gowin EDA, once)

1. Create a new project for device **GW1NSR-LV4CQN48PC7/I6**.
2. Open **Tools → IP Core Generator → Gowin_EMPU_M3**.
   - Turn on **GPIO** and **UART0**.
   - Set **SRAM = 16 KB**. If you pick another size, change `LENGTH` for SRAM in `fw/gowin_m3.ld` to match.
3. Add `hw/top.v`, `hw/top.cst` and the generated IP files to the project.
4. Open the generated `gowin_empu.v` and check its port names against the instance in `top.v`. Some IP versions have `gpioin`/`gpioout`/`gpioouten`; others have a single `inout [15:0] gpio`.
5. Under **Project → Configuration → Dual-Purpose Pin**, leave **JTAG unticked**. Ticking it can lock you out of JTAG programming.
6. Run Synthesize and Place & Route to get `impl/pnr/<project>.fs`.

## 2. Firmware

Build with PowerShell:
```powershell
$env:ARM_GCC_BIN = "$env:LOCALAPPDATA\stm32cube\bundles\gnu-tools-for-stm32\14.3.1+st.2\bin"
```
```powershell
.\fw\build.ps1
```
Set `ARM_GCC_BIN` to wherever `arm-none-eabi-gcc` is installed on your PC, or leave it unset if the compiler is already on PATH. If you have make, `cd fw` and run `make`.

The output is `fw/blink.bin`, about 256 bytes.

## 3. Program (Gowin Programmer)

> Gowin Programmer needs the **FTDI driver** on interface 0. If you switched it to WinUSB for openFPGALoader, switch it back first: in Device Manager, uninstall **JTAG Debugger**, then replug the board.

1. In Gowin Programmer, choose Operation **MCU Mode → Embedded Flash: Erase, Program**.
2. Set the FPGA file to the `.fs` from step 1 and the firmware file to `fw/blink.bin`.
3. Click **Program**, then press reset or power-cycle the board.

Expected result: the LED blinks twice a second. With an external 3.3 V USB-UART dongle (pin 8 to RX, GND to GND), the terminal shows `Hello from M3` once per blink.

## 4. Items to verify

| Item | Where | Assumed value |
|---|---|---|
| GPIO0 base address | `GOWIN_M3.h` in the SDK | `0x40010000` |
| UART0 base address | `GOWIN_M3.h` | `0x40004000` |
| Flash size | Datasheet | 32 KB |
| SRAM size | IP generator setting | 16 KB |
| EMPU port names | Generated `gowin_empu.v` | `sys_clk`, `reset_n`, `gpioin`/`gpioout`/`gpioouten`, `uart0_txd`/`uart0_rxd` |
| HCLK | `top.v` and `SYSTEM_CORE_CLOCK` | 27 MHz (crystal, no PLL) |

## Teaching note

UART0 uses an integer divider: `BAUDDIV` = 27e6 / 115200 = 234, so the baud rate is +0.16% off. The FPGA lab's NCO generator is off by only -0.04 ppm from its INC value, so the crystal's own tolerance dominates. Comparing the two on a scope shows how clock-frequency uncertainty feeds into serial timing.
