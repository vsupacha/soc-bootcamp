#!/usr/bin/env python3
"""socgen - build a custom Tang Nano 4K MCU from generic APB2 components.

    python tools/socgen.py socs/uart3.toml            # check + generate into soc_builds/<name>/
    python tools/socgen.py socs/uart3.toml --check    # checks and report only

Phases (each one can fail with a clear message):
  1. Check      : component exists and has RTL, slots <= 12, pins exist / unique / right bank,
                  LUT and FF budget.
  2. Addresses  : slot n -> 0x40002400 + 0x100*(n-1); sys block always slot 1.
  3. Hardware   : soc_top.v (EMPU + APB2 slots + instances + pins), soc.cst, build.tcl,
                  ip_features.txt (EMPU config.v defines), RTL copies.
  4. BSP        : soc.h (instance pointers), soc.c (probe + self-tests), drivers + headers.
  5. Firmware   : main.c (console report + LED: slow blink = all self-tests pass), build.ps1.
Then run soc_builds/<name>/run.ps1 to build with Gowin EDA + GCC and program the board.
Needs Python 3.11+ (tomllib). No other packages.
"""
import argparse, shutil, sys, tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # fpga-bootcamp/
COMP = ROOT / 'components'
TEMPL = Path(__file__).resolve().parent / 'socgen_templates'

APB2_BASE, SLOT_SPAN, MAX_SLOTS = 0x40002400, 0x100, 12
DEVICE = dict(lut=4608, ff=3456)                         # GW1NSR-4C
DEVICE_BSRAM = 10                                        # 18 Kbit block RAMs
EMPU_FIXED = dict(lut=60, ff=40)                         # reset sync, IRQ OR, glue (estimate)
BUDGET = 0.80                                            # leave room for routing

# Tang Nano 4K (QN48) pins. bank voltage from the board; VERIFY against the schematic.
PINS = {}
for p in [10, 39, 40, 41, 42, 43, 44, 45, 46]: PINS[p] = ('3v3', 'LVCMOS33')
for p in range(27, 35):                        PINS[p] = ('2v5', 'LVCMOS25')
for p in range(13, 24):                        PINS[p] = ('1v8', 'LVCMOS18')
RESERVED = {45: '27 MHz clock', 10: 'LED (GPIO0 bit 0)', 15: 'reset button S2',
            1: 'SPI flash', 2: 'SPI flash', 47: 'SPI flash', 48: 'SPI flash',
            3: 'JTAG', 4: 'JTAG', 5: 'JTAG', 6: 'JTAG', 7: 'JTAG', 9: 'DONE'}


class SocError(Exception):
    pass


def load_components():
    comps = {}
    for f in sorted(COMP.glob('*/component.toml')):
        d = tomllib.loads(f.read_text(encoding='utf-8'))
        c = d['component']
        c['dir'] = f.parent
        c['resources'] = d.get('resources', {})
        c['params'] = d.get('params', {})
        c['pins'] = d.get('pins', [])
        comps[c['type']] = c
    return comps


def check(man, comps):
    """Phase 1 + 2: validate the manifest and assign slots. Returns (instances, report lines, warnings)."""
    errs, warns = [], []
    soc = man['soc']
    insts = [dict(type='sys', name='sys', pins={}, params={})]
    for i, p in enumerate(man.get('periph', [])):
        t = p.get('type')
        if t not in comps:
            errs.append(f"periph #{i+1}: unknown type '{t}' (known: {', '.join(sorted(comps))})")
            continue
        if comps[t].get('singleton'):
            errs.append(f"periph #{i+1}: '{t}' is added automatically; remove it from the manifest")
            continue
        if comps[t]['status'] == 'spec':
            errs.append(f"periph #{i+1}: '{t}' is spec-only (no RTL yet in {comps[t]['dir'].name}/)")
            continue
        insts.append(dict(type=t, name=p.get('name', ''), pins=p.get('pins', {}),
                          params=p.get('params', {}), io=p.get('io', {})))

    # names + instance numbers per type
    count = {}
    for it in insts:
        n = count.get(it['type'], 0); count[it['type']] = n + 1
        it['inst'] = n
        if not it['name']:
            it['name'] = f"{it['type']}{n}"
        it['macro'] = it['name'].upper()
    names = [it['name'] for it in insts]
    for n in set(names):
        if names.count(n) > 1: errs.append(f"duplicate instance name '{n}'")

    # slots
    if len(insts) > MAX_SLOTS:
        errs.append(f"{len(insts)} APB2 peripherals (incl. sys) but the EMPU has only {MAX_SLOTS} slots")
    for s, it in enumerate(insts, start=1):
        it['slot'] = s
        it['base'] = APB2_BASE + SLOT_SPAN * (s - 1)

    # pins
    used = {}
    con = man.get('console', {'tx': 44, 'rx': 46})
    for role, pin in con.items():
        used[pin] = f'console {role}'
    for it in insts:
        c = comps[it['type']]
        known = {p['name']: p for p in c['pins']}
        for pname, pin in it['pins'].items():
            if pname not in known:
                errs.append(f"{it['name']}: '{it['type']}' has no pin '{pname}' (has: {', '.join(known) or 'none'})")
                continue
            if pin in RESERVED:
                errs.append(f"{it['name']}.{pname}: pin {pin} is reserved ({RESERVED[pin]})"); continue
            if pin not in PINS:
                errs.append(f"{it['name']}.{pname}: pin {pin} is not a known user I/O on the Tang Nano 4K"); continue
            if pin in used:
                errs.append(f"{it['name']}.{pname}: pin {pin} already used by {used[pin]}"); continue
            used[pin] = f"{it['name']}.{pname}"
            bank = PINS[pin][0]
            want = it.get('io', {}).get(pname, '3v3')
            if bank != want:
                errs.append(f"{it['name']}.{pname}: pin {pin} is in a {bank} bank but the device side is {want}. "
                            f"Pick a 3.3 V pin (10, 39-46) or set io.{pname} = \"{bank}\" if a level shifter / "
                            f"{bank} part is used.")
            elif bank != '3v3':
                warns.append(f"{it['name']}.{pname}: pin {pin} runs at {bank} (VERIFY bank VCCIO on the schematic)")
        for pname in known:
            if pname not in it['pins']:
                warns.append(f"{it['name']}.{pname}: not connected to a pin (internal use only)")
    for role, pin in con.items():
        if pin in RESERVED or PINS.get(pin, ('',))[0] != '3v3':
            errs.append(f"console {role}: pin {pin} must be a free 3.3 V pin")

    # resources
    lut, ff = EMPU_FIXED['lut'], EMPU_FIXED['ff']
    for it in insts:
        r = comps[it['type']]['resources']
        nomodel = str(it['params'].get('MODEL', 1)) == '0' and 'lut_nomodel' in r
        it['lut'] = r['lut_nomodel'] if nomodel else r.get('lut', 0)
        it['ff'] = r['ff_nomodel'] if nomodel else r.get('ff', 0)
        lut += it['lut']; ff += it['ff']
    # block RAM: the M3 SRAM uses sram_kb/2 BSRAMs (2 KB each), peripherals declare theirs
    kb = soc.get('sram_kb', 16)
    if kb not in (2, 4, 8, 16):
        errs.append(f"sram_kb = {kb}: must be 2, 4, 8 or 16")
        kb = 16
    bsram = kb // 2 + sum(comps[it['type']]['resources'].get('bsram', 0) for it in insts)
    if bsram > DEVICE_BSRAM:
        errs.append(f"BSRAM {bsram} > device {DEVICE_BSRAM} (M3 SRAM {kb} KB uses {kb // 2}; "
                    f"lower [soc] sram_kb or remove a memory-hungry peripheral)")
    res = dict(lut=lut, ff=ff, bsram=bsram)
    for k in ('lut', 'ff'):
        frac = res[k] / DEVICE[k]
        if frac > 1.0:
            errs.append(f"{k.upper()} {res[k]} > device {DEVICE[k]} ({frac:.0%})")
        elif frac > BUDGET:
            warns.append(f"{k.upper()} {res[k]} = {frac:.0%} of the device (> {BUDGET:.0%}: routing may fail)")
    if errs:
        raise SocError('\n'.join('  ERROR ' + e for e in errs))
    return insts, con, res, warns


# ------------------------------------------------------------------ phase 3: hardware
def gen_top(man, comps, insts, con):
    soc = man['soc']
    clk_hz = soc.get('clk_hz', 27_000_000)
    ports = ['    input  wire clk',      # pin 45, 27 MHz
             '    input  wire rst_n',    # pin 15, button S2 (1.8 V bank)
             '    output wire led',      # pin 10
             '    output wire con_tx']
    if 'rx' in con: ports.append('    input  wire con_rx')
    body, inst_txt = [], []
    for it in insts:
        c = comps[it['type']]; s = it['slot']
        body.append(f"    wire        psel_{s}, pready_{s}, pslverr_{s}, irq_{s};\n"
                    f"    wire [31:0] prdata_{s};")
        conns = [f".pclk(master_pclk)", f".rst_n(prst_n)", f".psel(psel_{s})", ".penable(master_penable)",
                 ".pwrite(master_pwrite)", ".paddr(master_paddr)", ".pwdata(master_pwdata)", ".pstrb(master_pstrb)",
                 f".prdata(prdata_{s})", f".pready(pready_{s})", f".pslverr(pslverr_{s})", f".irq(irq_{s})"]
        if it['type'] == 'sys':
            conns += [".irq_in(irq_vec)", ".prst_raw(master_prst)", ".dbg()"]
        for p in c['pins']:
            pn, top = p['name'], f"{it['name']}_{p['name']}"
            pin = it['pins'].get(pn)
            if p['kind'] == 'od':
                if pin is not None:
                    ports.append(f"    inout  wire {top}")
                    body.append(f"    wire {top}_low;\n    assign {top} = {top}_low ? 1'b0 : 1'bz;")
                    conns += [f".{pn}_low({top}_low)", f".{pn}_in({top})"]
                else:
                    conns += [f".{pn}_low()", f".{pn}_in(1'b1)"]
            elif p['dir'] == 'out':
                if pin is not None:
                    ports.append(f"    output wire {top}"); conns.append(f".{pn}({top})")
                else:
                    conns.append(f".{pn}()")
            else:
                if pin is not None:
                    ports.append(f"    input  wire {top}"); conns.append(f".{pn}({top})")
                else:
                    conns.append(f".{pn}(1'b1)")
        params = dict(c['params']); params.update(it['params'])
        plist = [f".INST({it['inst']})", f".SLOT({s})", f".CLK_HZ({clk_hz})"] +                 ([f".N_IRQ({MAX_SLOTS + 1})"] if it['type'] == 'sys' else []) + \
                [f".{k}({v})" for k, v in params.items()]
        inst_txt.append(f"    // slot {s} @ 0x{it['base']:08X}: {it['name']} ({it['type']})\n"
                        f"    {c['module']} #({', '.join(plist)}) u_{it['name']} (\n        " +
                        ',\n        '.join(conns) + ');')
    empu = ['.sys_clk(clk)', '.reset_n(rst_n)', '.gpioin(gpio_in)', '.gpioout(gpio_out)', '.gpioouten(gpio_oe)',
            '.uart0_txd(con_tx)', '.uart0_rxd(' + ('con_rx' if 'rx' in con else "1'b1") + ')',
            '.master_pclk(master_pclk)', '.master_prst(master_prst)', '.master_penable(master_penable)',
            '.master_paddr(master_paddr)', '.master_pwrite(master_pwrite)', '.master_pwdata(master_pwdata)',
            '.master_pstrb(master_pstrb)', '.master_pprot()', '.user_int_0(irq_1)']
    for it in insts:
        s = it['slot']
        empu += [f'.master_psel{s}(psel_{s})', f'.master_prdata{s}(prdata_{s})',
                 f'.master_pready{s}(pready_{s})', f'.master_pslverr{s}(pslverr_{s})']
    irq_bits = ' '.join(f"irq_vec[{it['slot']}] = irq_{it['slot']};" for it in insts if it['slot'] > 1)
    return f"""// GENERATED by tools/socgen.py from {man['_file']} - do not edit, regenerate instead.
// SoC "{soc['name']}": hard Cortex-M3 (Gowin_EMPU) + {len(insts)} APB2 peripherals.
module soc_top (
{(','+chr(10)).join(ports)}
);
    // ---- EMPU APB2 master ----
    wire        master_pclk, master_prst, master_penable, master_pwrite;
    wire [7:0]  master_paddr;
    wire [31:0] master_pwdata;
    wire [3:0]  master_pstrb;
    wire [15:0] gpio_in, gpio_out, gpio_oe;

    // Peripheral reset = board reset synchronized to pclk (master_prst polarity is still unverified;
    // 01_sys reports its level in STATUS[5]).
    reg [2:0] rsync;
    always @(posedge master_pclk or negedge rst_n)
        if (!rst_n) rsync <= 3'b000; else rsync <= {{rsync[1:0], 1'b1}};
    wire prst_n = rsync[2];

{chr(10).join(body)}
    reg [{MAX_SLOTS}:0] irq_vec;
    always @* begin irq_vec = 0; {irq_bits} end

    Gowin_EMPU_Top u_m3 (
        {(','+chr(10)+'        ').join(empu)});

    assign led     = gpio_oe[0] ? gpio_out[0] : 1'b0;
    assign gpio_in = {{15'b0, led}};

{(chr(10)+chr(10)).join(inst_txt)}
endmodule
"""


def gen_cst(comps, insts, con):
    L = ['// GENERATED by tools/socgen.py', 'IO_LOC  "clk" 45;', 'IO_PORT "clk" IO_TYPE=LVCMOS33;',
         'IO_LOC  "rst_n" 15;', 'IO_PORT "rst_n" IO_TYPE=LVCMOS18 PULL_MODE=UP;',
         'IO_LOC  "led" 10;', 'IO_PORT "led" IO_TYPE=LVCMOS33 DRIVE=8;',
         f'IO_LOC  "con_tx" {con["tx"]};', 'IO_PORT "con_tx" IO_TYPE=LVCMOS33;']
    if 'rx' in con:
        L += [f'IO_LOC  "con_rx" {con["rx"]};', 'IO_PORT "con_rx" IO_TYPE=LVCMOS33 PULL_MODE=UP;']
    for it in insts:
        for p in comps[it['type']]['pins']:
            pin = it['pins'].get(p['name'])
            if pin is None: continue
            top = f"{it['name']}_{p['name']}"
            opts = f"IO_TYPE={PINS[pin][1]}"
            if p.get('pull'): opts += f" PULL_MODE={p['pull']}"
            L += [f'IO_LOC  "{top}" {pin};', f'IO_PORT "{top}" {opts};']
    return '\n'.join(L) + '\n'


def gen_features(man, insts):
    kb = man['soc'].get('sram_kb', 16)
    brams = {2: 1, 4: 2, 8: 4, 16: 8}[kb]
    f = ['GOWIN_GPIO_SUPPORT', 'GOWIN_UART0_SUPPORT', 'GOWIN_APB2_SUPPORT', 'GOWIN_INT0_SUPPORT']
    f += [f"GOWIN_APB2_M{it['slot']}_SUPPORT" for it in insts]
    f.append(f'NUM_BRAMS_{brams}')
    return '\n'.join(f) + '\n'


def gen_tcl(man, rtl_files):
    lines = ['# GENERATED by tools/socgen.py - Gowin EDA batch build: gw_sh build.tcl (from hw/)',
             'set_device -name GW1NSR-4C GW1NSR-LV4CQN48PC6/I5', 'add_file soc_top.v', 'add_file soc.cst',
             'add_file soc.sdc']
    lines += [f'add_file rtl/{f.name}' for f in rtl_files]
    lines += ['add_file ip/gowin_empu/gowin_empu_top.v', 'add_file ip/gowin_empu/gowin_empu.v',
              'set_option -top_module soc_top', 'set_option -include_path {ip/gowin_empu}',
              f"set_option -output_base_name {man['soc']['name']}", 'set_option -verilog_std v2001',
              'run all']
    return '\n'.join(lines) + '\n'


# ------------------------------------------------------------------ phase 4: BSP
def gen_soc_h(man, comps, insts, res):
    soc = man['soc']
    inc = sorted({h.split('/')[-1] for it in insts for h in comps[it['type']]['headers'] if h.startswith('fw/')})
    L = [f"/* GENERATED by tools/socgen.py from {man['_file']} - do not edit. */",
         '#ifndef SOC_H', '#define SOC_H'] + [f'#include "{h}"' for h in inc] + [
         '', f'#define SOC_NAME     "{soc["name"]}"', f"#define SOC_CLK_HZ   {soc.get('clk_hz', 27_000_000)}UL",
         f'#define SOC_N_PERIPH {len(insts)}', '']
    for it in insts:
        c = comps[it['type']]
        pins = ', '.join(f'{k}={v}' for k, v in it['pins'].items()) or 'no pins'
        L.append(f"#define {it['macro']:<10} (({c['ctype']} *) 0x{it['base']:08X}UL)   /* slot {it['slot']}, {pins} */")
        if it['slot'] > 1:
            L.append(f"#define {it['macro']}_IRQ_BIT (1u << {it['slot']})               /* in SYS->IRQ_PENDING */")
    for t in sorted({it['type'] for it in insts if it['type'] != 'sys'}):
        group = [it for it in insts if it['type'] == t]
        L.append(f"#define SOC_N_{t.upper()} {len(group)}")
        L.append(f"extern {comps[t]['ctype']} * const soc_{t}[SOC_N_{t.upper()}];")
    L += ['', 'typedef struct { const char *name, *type; uint32_t slot, base, id; int (*selftest)(void); } soc_periph_t;',
          'extern const soc_periph_t soc_periph[SOC_N_PERIPH];',
          '/* Probe every slot (ID + INFO.slot), run every self-test. Returns number of failures. */',
          'int soc_check(void (*print)(const char *));', '#endif', '']
    return '\n'.join(L)


def gen_soc_c(man, comps, insts):
    L = [f"/* GENERATED by tools/socgen.py from {man['_file']} - do not edit. */", '#include "soc.h"', '']
    for it in insts:
        c = comps[it['type']]
        L.append(f"static int st_{it['name']}(void) {{ return {c['selftest']}({it['macro']}); }}")
    for t in sorted({it['type'] for it in insts if it['type'] != 'sys'}):
        group = [it['macro'] for it in insts if it['type'] == t]
        L.append(f"{comps[t]['ctype']} * const soc_{t}[SOC_N_{t.upper()}] = {{ {', '.join(group)} }};")
    L += ['', 'const soc_periph_t soc_periph[SOC_N_PERIPH] = {']
    for it in insts:
        fc = comps[it['type']]['fourcc']
        L.append(f"    {{ \"{it['name']}\", \"{it['type']}\", {it['slot']}, 0x{it['base']:08X}UL, "
                 f"FOURCC('{fc[0]}','{fc[1]}','{fc[2]}','{fc[3]}'), st_{it['name']} }},")
    L += ['};', '', r'''static void hex32(char *p, uint32_t v) { for (int i = 7; i >= 0; i--, v >>= 4) p[i] = "0123456789ABCDEF"[v & 15]; }

int soc_check(void (*print)(const char *))
{
    int fails = 0;
    print("SoC " SOC_NAME ": slot base     ID       INFO     self-test\r\n");
    for (int i = 0; i < SOC_N_PERIPH; i++) {
        const soc_periph_t *p = &soc_periph[i];
        volatile uint32_t *r = (volatile uint32_t *)p->base;
        uint32_t id = r[0], info = r[REG_INFO / 4];
        int ok_id = (id == p->id) && ((info & 0xFFu) == p->slot);
        int st = ok_id ? p->selftest() : -1;
        char line[64] = "  sN  XXXXXXXX XXXXXXXX XXXXXXXX ";
        line[3] = (char)('0' + p->slot % 10); if (p->slot >= 10) line[2] = '1';
        hex32(line + 6, p->base); hex32(line + 15, id); hex32(line + 24, info);
        print(line); print(st == 0 ? "PASS " : ok_id ? "FAIL " : "NO-ID "); print(p->name); print("\r\n");
        if (st != 0) fails++;
    }
    return fails;
}
''']
    return '\n'.join(L)


# ------------------------------------------------------------------ main
def generate(man, comps, insts, con, res, warns, out):
    hw, fw, bsp = out / 'hw', out / 'fw', out / 'fw' / 'bsp'
    for d in (hw / 'rtl', bsp):
        d.mkdir(parents=True, exist_ok=True)
    rtl = []
    for t in dict.fromkeys(it['type'] for it in insts):
        c = comps[t]
        for f in c['rtl']:
            src = (c['dir'] / f).resolve(); shutil.copy2(src, hw / 'rtl' / src.name); rtl.append(src)
        for f in c['headers'] + c.get('sources', []):
            shutil.copy2(c['dir'] / f, bsp / Path(f).name)
    shutil.copy2(COMP / 'include' / 'tester_common.h', bsp)
    (hw / 'soc_top.v').write_text(gen_top(man, comps, insts, con), encoding='ascii')
    (hw / 'soc.cst').write_text(gen_cst(comps, insts, con), encoding='ascii')
    (hw / 'build.tcl').write_text(gen_tcl(man, rtl), encoding='ascii')
    period = 1e9 / man['soc'].get('clk_hz', 27_000_000)
    sdc = ['// GENERATED by tools/socgen.py',
           f'create_clock -name clk -period {period:.3f} [get_ports {{clk}}]']
    (hw / 'soc.sdc').write_text('\n'.join(sdc) + '\n', encoding='ascii')
    (hw / 'ip_features.txt').write_text(gen_features(man, insts), encoding='ascii')
    (bsp / 'soc.h').write_text(gen_soc_h(man, comps, insts, res), encoding='ascii')
    (bsp / 'soc.c').write_text(gen_soc_c(man, comps, insts), encoding='ascii')
    for f in ('startup.c', 'gowin_m3_min.h'):
        shutil.copy2(ROOT / 'm3_blink' / 'fw' / f, fw / f)
    ld = (ROOT / 'm3_blink' / 'fw' / 'gowin_m3.ld').read_text(encoding='ascii')
    (fw / 'gowin_m3.ld').write_text(ld.replace('LENGTH = 16K', f"LENGTH = {man['soc'].get('sram_kb', 16)}K"), encoding='ascii')
    shutil.copy2(TEMPL / 'main.c', fw / 'main.c')
    shutil.copy2(TEMPL / 'fw_build.ps1', fw / 'build.ps1')
    shutil.copy2(TEMPL / 'run.ps1', out / 'run.ps1')
    (out / 'SOC_MAP.md').write_text(report(man, comps, insts, con, res, warns), encoding='utf-8')


def report(man, comps, insts, con, res, warns):
    L = [f"# SoC `{man['soc']['name']}` (generated from `{man['_file']}`)", '',
         '| Slot | Base | Instance | Type | Pins | LUT | FF |', '|---|---|---|---|---|---|---|']
    for it in insts:
        pins = ', '.join(f'{k}={v}' for k, v in it['pins'].items()) or '-'
        L.append(f"| {it['slot']} | `0x{it['base']:08X}` | {it['macro']} | {it['type']} | {pins} | {it['lut']} | {it['ff']} |")
    L += ['', f"Console (hard UART0): " + ', '.join(f'{k}={v}' for k, v in con.items()),
          f"Resources (estimate incl. glue): LUT {res['lut']}/{DEVICE['lut']} ({res['lut']/DEVICE['lut']:.0%}), "
          f"FF {res['ff']}/{DEVICE['ff']} ({res['ff']/DEVICE['ff']:.0%}), BSRAM {res['bsram']}/{DEVICE_BSRAM}", '',
          'Interrupts: every peripheral IRQ -> SYS->IRQ_PENDING[slot] -> USER_INT0 (IRQn 1).', '']
    if warns:
        L += ['Warnings:'] + [f'- {w}' for w in warns]
    return '\n'.join(L) + '\n'


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('manifest')
    ap.add_argument('--check', action='store_true', help='validate and print the map only')
    ap.add_argument('--out', help='output folder (default soc_builds/<name>)')
    a = ap.parse_args()
    mf = Path(a.manifest)
    man = tomllib.loads(mf.read_text(encoding='utf-8'))
    man['_file'] = mf.as_posix()
    comps = load_components()
    try:
        insts, con, res, warns = check(man, comps)
    except SocError as e:
        print(f"socgen: {mf} cannot be built:\n{e}"); return 1
    print(report(man, comps, insts, con, res, warns))
    if a.check: return 0
    out = Path(a.out) if a.out else ROOT / 'soc_builds' / man['soc']['name']
    generate(man, comps, insts, con, res, warns, out)
    print(f"Generated {out}\nNext: powershell -File {out / 'run.ps1'}   (add -NoProgram to build only)")
    return 0


if __name__ == '__main__':
    sys.exit(main())
