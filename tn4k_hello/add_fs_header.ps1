# Add a Gowin-style "//Key: value" header to an Apicula .fs so Gowin programmer_cli accepts it.
# Apicula writes the configuration checksum into the footer line that starts with byte 0x0A;
# Gowin's programmer expects the same value in the //CheckSum and //UserCode header lines.
param(
    [Parameter(Mandatory)][string]$In,
    [Parameter(Mandatory)][string]$Out,
    [string]$Device = 'GW1NSR-4C',
    [string]$Part   = 'GW1NSR-LV4CQN48PC6/I5',
    [string]$Pkg    = 'GW1NSR-4C-QFN48P'
)
$ErrorActionPreference = 'Stop'
$lines = [IO.File]::ReadAllLines((Resolve-Path $In))
$ck = $lines | Where-Object { $_.Length -eq 64 -and $_.StartsWith('00001010') } | Select-Object -Last 1
if (-not $ck) { throw "No checksum (0x0A) line found in $In" }
$sum = [Convert]::ToUInt64($ck, 2) -band 0xFFFF
$hdr = @(
    '//File Title: Bitstream file (Apicula, header added for Gowin programmer)',
    "//Device: $Device",
    "//Part Number: $Part",
    "//Device-package: $Pkg",
    '//BackgroundProgramming: OFF',
    ('//CheckSum: 0x{0:X4}' -f $sum),
    ('//UserCode: 0x{0:X8}' -f $sum),
    '//LoadingRate: 2.500MHz',
    '//CRCCheck: ON',
    '//Compress: OFF',
    '//Encryption: OFF',
    '//SecurityBit: ON',
    '//SecureMode: OFF',
    '//JTAGAsRegularIO: OFF',
    '//MultiBootSPIAddr: 0x00000000'
)
$body = $lines | Where-Object { -not $_.StartsWith('//') }
[IO.File]::WriteAllLines((Join-Path (Get-Location) $Out), [string[]]($hdr + $body))
('{0} -> {1} (checksum 0x{2:X4})' -f $In, $Out, $sum)
