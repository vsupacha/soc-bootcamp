"""Split a flat firmware image into four byte-lane $readmemh files for soc_top.v.

usage: python mkhex.py fw.bin OUTDIR [RAM_BYTES]
Writes OUTDIR/fw_b0.hex .. fw_b3.hex, one byte per line, RAM_BYTES/4 lines each.
"""
import sys
from pathlib import Path

def main() -> None:
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    ram = int(sys.argv[3]) if len(sys.argv) > 3 else 16384
    data = src.read_bytes()
    if len(data) > ram:
        sys.exit(f"firmware is {len(data)} bytes, RAM is {ram}")
    data = data.ljust(ram, b"\0")
    for lane in range(4):
        lines = (f"{b:02x}" for b in data[lane::4])
        (out / f"fw_b{lane}.hex").write_text("\n".join(lines) + "\n")
    print(f"{src.name}: {src.stat().st_size} of {ram} bytes used")

if __name__ == "__main__":
    main()
