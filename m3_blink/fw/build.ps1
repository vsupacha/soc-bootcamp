# Build firmware without make.
# Set $env:ARM_GCC_BIN to the toolchain's bin folder if arm-none-eabi-gcc is not on PATH.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$p = if ($env:ARM_GCC_BIN) { Join-Path $env:ARM_GCC_BIN '' } else { '' }
& "${p}arm-none-eabi-gcc" -mcpu=cortex-m3 -mthumb -Os -g -Wall -ffunction-sections -fdata-sections `
    startup.c main.c -T gowin_m3.ld -nostartfiles '-Wl,--gc-sections' '-Wl,-Map=blink.map' --specs=nano.specs -o blink.elf
& "${p}arm-none-eabi-size" blink.elf
& "${p}arm-none-eabi-objcopy" -O binary blink.elf blink.bin
"Built blink.bin ($((Get-Item blink.bin).Length) bytes)"
