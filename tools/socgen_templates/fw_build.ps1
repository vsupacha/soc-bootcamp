# Build the generated SoC firmware (all .c in fw/ and fw/bsp/). Output: fw/soc.bin
# Set $env:ARM_GCC_BIN to the toolchain's bin folder if arm-none-eabi-gcc is not on PATH.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$p = if ($env:ARM_GCC_BIN) { Join-Path $env:ARM_GCC_BIN '' } else { '' }
$src = @(Get-ChildItem *.c, bsp\*.c | ForEach-Object { $_.FullName })
& "${p}arm-none-eabi-gcc" -mcpu=cortex-m3 -mthumb -std=c11 -Os -g -Wall -Wextra -ffunction-sections -fdata-sections `
    -I . -I bsp $src -T gowin_m3.ld -nostartfiles '-Wl,--gc-sections' '-Wl,-Map=soc.map' --specs=nano.specs -o soc.elf
if ($LASTEXITCODE -ne 0) { throw 'firmware build failed' }
& "${p}arm-none-eabi-size" soc.elf
& "${p}arm-none-eabi-objcopy" -O binary soc.elf soc.bin
"Built soc.bin ($((Get-Item soc.bin).Length) bytes)"
