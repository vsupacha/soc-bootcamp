# SoC Bootcamp

Project-based bootcamp: build your own MCU on the Sipeed Tang Nano 4K (hard Cortex-M3 + FPGA), then use it as a chip tester (TI ADS1115 I2C timing). Co-design with Claude: participants write the specs and register maps, and Claude writes the RTL and drivers, which are then reviewed and simulated.

- Website (GitHub Pages, Quarto): `index.qmd`, `content/`. Published by `.github/workflows/publish.yml` to https://vsupacha.github.io/soc-bootcamp/
- Setup and how-to (also a Claude skill): `skills.md`
- Projects that work on hardware: `tn4k_hello/`, `m3_blink/`, `i2c_tester/`
- Generic SoC components and generator: `components/`, `tools/socgen.py`, `socs/`
- Course drafts: `course/`

Preview the site locally:

    quarto preview
