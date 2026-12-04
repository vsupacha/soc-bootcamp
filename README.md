# SoC Bootcamp

AI-assisted bootcamp: learn to use Claude with `skills.md` to automate building your own SoC on the Sipeed Tang Nano 4K (hard Cortex-M3 + FPGA), then use it as a tester for functional testing and validation of serial communication (UART, I2C; TI ADS1115). Five stages, each confirmed with evidence: S1 dev tools (logic blink), S2 basic SoC architecture (M3 blink), S3 customized SoC (custom UART, "hello, world"), S4 tunable peripherals (clock/timing uncertainty, shmoo), S5 full custom chip (vector engine + I2C tester). Participants write the specs; Claude writes the RTL, drivers and vectors; the team reviews and simulates them.

- Website (GitHub Pages, Quarto): `index.qmd`, `content/`. Published by `.github/workflows/publish.yml` to https://vsupacha.github.io/soc-bootcamp/
- Setup and how-to (also a Claude skill): `skills.md`
- Projects that work on hardware: `tn4k_hello/`, `m3_blink/`, `i2c_tester/`
- Generic SoC components and generator: `components/`, `tools/socgen.py`, `socs/`
- Course drafts: `course/`

Preview the site locally:

    quarto preview
