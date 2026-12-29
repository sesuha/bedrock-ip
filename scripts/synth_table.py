#!/usr/bin/env python3
"""Measure every block and write docs/results.md.

LUTs, flip-flops and cell area come from the block on its own. Fmax needs a
placed and routed design, so each block is wrapped in registers: inputs come
from a shift register and outputs feed a registered XOR chain. That way every
measured path starts and ends at a flip-flop, and the pin count stays small.

Usage: synth_table.py [block ...]     (all blocks and docs/results.md if none)
"""

import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

from common import BUILD, JOBS, ROOT, library, markdown_table, update_section, write

LIB = ROOT / "pdk" / "sky130_fd_sc_hd__tt_025C_1v80.lib"
PINS = [4, 15, 16, 10, 17, 18]  # any free pins: clock, input and output per clock domain
RTL = " ".join(str(p) for p in sorted((ROOT / "rtl").glob("bedrock_*.sv")))


def sh(*args):
    result = subprocess.run(args, capture_output=True, text=True, cwd=ROOT)
    if result.returncode:
        raise SystemExit(f"{args[0]} failed\n{(result.stdout + result.stderr)[-3000:]}")
    return result.stdout + result.stderr


def cells(netlist, module):
    kinds = [c["type"] for c in netlist["modules"][module]["cells"].values()]
    luts = sum(k in ("LUT1", "LUT2", "LUT3", "LUT4", "ALU") for k in kinds)
    ffs = sum(k.startswith("DFF") for k in kinds)
    rams = sum(k.startswith("RAM16") for k in kinds)
    return luts, ffs, rams


def wrapper(module, params, ports, clocks):
    """Verilog that surrounds every non-clock port with registers."""
    ios, body, pins = [], [], []
    for clk, names in clocks.items():
        ios += [f"input {clk}", f"input {clk}_si", f"output {clk}_so"]
        pins.append(f".{clk}({clk})")
        width = {"input": 0, "output": 0}
        for name in names:
            side, bits = ports[name]["direction"], len(ports[name]["bits"])
            bus = "si" if side == "input" else "o"
            pins.append(f".{name}({clk}_{bus}_q[{width[side]} +: {bits}])" if side == "input"
                        else f".{name}({clk}_o[{width[side]} +: {bits}])")
            width[side] += bits
        i, o = max(width["input"], 1), max(width["output"], 1)
        body.append(f"""
  reg [{i}:0] {clk}_si_q; always @(posedge {clk}) {clk}_si_q <= {{{clk}_si_q[{i - 1}:0], {clk}_si}};
  wire [{o - 1}:0] {clk}_o; reg [{o - 1}:0] {clk}_o_q; reg [{o}:0] {clk}_x;
  always @(posedge {clk}) begin
    {clk}_o_q <= {clk}_o; {clk}_x <= {{{clk}_x[{o - 1}:0] ^ {clk}_o_q, 1'b0}};
  end
  assign {clk}_so = {clk}_x[{o}];""")
    args = ", ".join(f".{k}({v})" for k, v in params.items())
    return (f"module wrap({', '.join(ios)});{''.join(body)}\n"
            f"  {module} #({args}) dut ({', '.join(pins)});\nendmodule\n")


def measure(item):
    name, entry = item
    module, params = entry["module"], entry.get("params", {})
    work = BUILD / "synth" / name
    work.mkdir(parents=True, exist_ok=True)
    setp = " ".join(f"-set {k} {v}" for k, v in params.items())
    load = f"read_verilog -sv {RTL}; " + (f"chparam {setp} {module}; " if setp else "")

    out = sh("yosys", "-q", "-p", f"{load} synth_gowin -nowidelut -top {module} -family gw2a -json {work}/fpga.json")
    netlist = json.loads((work / "fpga.json").read_text())
    luts, ffs, rams = cells(netlist, module)

    out = sh("yosys", "-p", f"{load} synth -flatten -top {module}; dfflibmap -liberty {LIB}; "
                            f"abc -liberty {LIB}; stat -liberty {LIB}")
    area = float(re.findall(r"Chip area for (?:top )?module '\S+': ([\d.]+)", out)[-1])

    fmax = "no clock"
    ports = netlist["modules"][module]["ports"]
    clocks = entry.get("clocks") or ({"clk": [p for p in ports if p != "clk"]} if "clk" in ports else {})
    if clocks:
        missing = set(ports) - set(clocks) - {p for names in clocks.values() for p in names}
        if missing:
            raise SystemExit(f"{name}: ports with no clock domain in library.yaml: {sorted(missing)}")
        (work / "wrap.v").write_text(wrapper(module, params, ports, clocks))
        io = [n for clk in clocks for n in (clk, f"{clk}_si", f"{clk}_so")]
        (work / "wrap.cst").write_text("".join(f'IO_LOC "{n}" {p};\n' for n, p in zip(io, PINS)))
        sh("yosys", "-q", "-p", f"read_verilog -sv {RTL} {work}/wrap.v; "
                                f"synth_gowin -nowidelut -top wrap -family gw2a -json {work}/wrap.json")
        out = sh("nextpnr-himbaechel", "--json", f"{work}/wrap.json", "--write", f"{work}/pnr.json",
                 "--device", "GW2AR-LV18QN88C8/I7", "--vopt", "family=GW2A-18C",
                 "--vopt", f"cst={work}/wrap.cst", "--freq", "200", "--timing-allow-fail")
        # Reported once after placement and again after routing: keep the last.
        final = dict(re.findall(r"Max frequency for clock\s+'(?:dut\.)?([^']+)': ([\d.]+) MHz", out))
        fmax = " / ".join(f"{float(final[c]):.0f}" for c in clocks)
    return name, dict(luts=luts, ffs=ffs, rams=rams, area=area, fmax=fmax)


def proof(entry):
    kinds = []
    for name in entry["formal"]:
        text = (ROOT / "formal" / f"{name}.sby").read_text(encoding="utf-8")
        kind = "prove" if re.search(r"^prove$", text, re.M) else "bmc"
        status = ROOT / "formal" / f"{name}_{kind}" / "status"
        if not status.exists() or not status.read_text().startswith("PASS"):
            raise SystemExit(f"formal/{name}.sby hasn't passed: run `make formal-{name}` first")
        kinds.append("unbounded" if kind == "prove" else "BMC to " + re.search(r"bmc: depth (\d+)", text)[1])
    return " + ".join(dict.fromkeys(kinds)) or "none"


def checks(entry):
    if not entry["tests"]:
        return "none"
    total = 0
    for test in entry["tests"]:
        total += sum(json.loads(p.read_text())["checks"] for p in (BUILD / "stats" / test).glob("*.json"))
    return f"{total:,}" if total else "directed"


def main():
    lib = library()
    names = sys.argv[1:] or list(lib)
    with ThreadPoolExecutor(JOBS) as pool:
        measured = dict(pool.map(measure, [(n, lib[n]) for n in names]))
    rows = []
    for name in names:
        entry, m = lib[name], measured[name]
        params = ", ".join(f"{k}={entry.get('show', {}).get(k, v)}" for k, v in entry.get("params", {}).items())
        rows.append([f"[`{entry['module']}`](docs/blocks/{name}.md)", params or "none", m["luts"], m["ffs"], m["rams"] or "", m["fmax"],
                     f"{m['area']:,.0f}", checks(entry), proof(entry)])
    table = markdown_table(["Block", "Parameters", "LUT", "FF", "RAM16", "Fmax (MHz)", "sky130 (µm²)",
                            "Items checked in simulation", "Proof"], rows)
    print(table)
    if sys.argv[1:]:
        return
    write(ROOT / "docs" / "results.md", f"""# Results

Generated by `make results`; don't edit by hand.

{table.replace("](docs/", "](")}
- **LUT, FF, RAM16:** Yosys `synth_gowin -nowidelut` for the GW2AR-18, block on its
  own. LUT includes carry cells. RAM16 is a 16-entry, 4-bit distributed RAM.
- **Fmax:** a nextpnr estimate after routing, one seed, aiming for 200 MHz, with
  registers around the block. It hasn't been measured on hardware. Two numbers
  mean two clocks.
- **sky130:** cell area from Yosys with the `sky130_fd_sc_hd` library at the typical
  corner, before layout. FIFO memories are built from flip-flops here.
- **Proof:** "unbounded" means proven for all time by k-induction. "BMC to N" means
  no failure exists within N steps of reset. Proofs use small parameters; each
  `formal/*.sby` file states them.
""")
    update_section(ROOT / "README.md", "results", table)


if __name__ == "__main__":
    main()
