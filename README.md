# SoC Bootcamp

AI-assisted bootcamp: learn to use an AI assistant such as Codex or Claude Code with `skills.md` to automate building your own SoC on the Sipeed Tang Nano 4K (hard Cortex-M3 + FPGA), then use it as a tester for functional testing and validation of serial communication (UART in the worksheets, plus reference material on I2C, SPI and I2S). Five stages, each confirmed with evidence: P01 dev tools (logic blink), P02 basic SoC architecture (M3 blink), P03 customized SoC (custom UART, "hello, world"), P04 tunable peripherals (clock/timing uncertainty, shmoo), P05 full custom chip (vector engine + UART receiver). Participants write the specs; the assistant writes the RTL, drivers and vectors; the team reviews and simulates them.

- Website (GitHub Pages, Quarto): `index.qmd`, `content/`. Published by `.github/workflows/publish.yml` to https://vsupacha.github.io/soc-bootcamp/
- [Prompt workflow reference handout (PDF)](handouts/2026-12-06_prompt_workflow_th.pdf) and [editable QMD](handouts/2026-12-06_prompt_workflow_th.qmd)
- On Windows, install Git for Windows, Python, Gowin EDA and your chosen AI desktop app, then clone this repo. See the [Git-based Pre-lab](content/pre_lab.qmd) and `skills.md` for tool checks.
- Projects that work on hardware: `tn4k_hello/`, `m3_blink/`, `i2c_tester/`
- Generic SoC components and generator: `components/`, `tools/socgen.py`, `socs/`
- Course drafts: `course/`

Preview the site locally:

    quarto preview
