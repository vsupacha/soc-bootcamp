# Regenerate the I2C bit-pattern vectors and run the 07_pattern testbench (A loopback, B I2C read,
# C corrupted expectation, D tVD sweep). Needs python and iverilog/vvp (OSS CAD Suite) on PATH.
# Run from anywhere:  powershell -File components\sim\run_pattern.ps1
$ErrorActionPreference = 'Stop'
$comp = Split-Path $PSScriptRoot -Parent                     # components/
$gen  = Join-Path $comp '..\tools\i2c_vectors.py'
Set-Location $comp
New-Item -ItemType Directory -Force sim\vec | Out-Null
python $gen --phases 4 --sample 3 --hex sim\vec\p4_s3.hex | Out-Null
foreach ($s in 0..15) { python $gen --phases 16 --sample $s --hex "sim\vec\p16_s$s.hex" | Out-Null }
iverilog -g2012 -o sim\tb_pattern.vvp sim\tb_pattern.v 07_pattern\rtl\pattern_apb.v ..\i2c_tester\rtl\ads1115_model.v
if ($LASTEXITCODE -ne 0) { throw 'iverilog failed' }
vvp -n sim\tb_pattern.vvp
