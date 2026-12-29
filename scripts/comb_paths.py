#!/usr/bin/env python3
"""Fail if any input reaches an output without passing through a flip-flop.

Blocks marked `registered: true` in library.yaml promise this. No assertion can
check it, because the behaviour is the same either way: it is a property of the
structure, so this walks the synthesized netlist instead.

Usage: comb_paths.py [block ...]
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

from common import ROOT, library

SEQUENTIAL = ("$dff", "$adff", "$sdff", "$aldff", "$dlatch", "$sr", "$mem")


def comb_paths(module, bug=None):
    """Returns ["input -> output", ...]."""
    define = f"-DBUG_{bug}" if bug else ""
    rtl = " ".join(str(p) for p in sorted((ROOT / "rtl").glob("bedrock_*.sv")))
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "netlist.json"
        subprocess.run(["yosys", "-q", "-p", f"read_verilog -sv {define} {rtl}; hierarchy -top {module}; "
                        f"proc; flatten; opt_clean; write_json {out}"], check=True)
        netlist = json.loads(out.read_text())["modules"][module]

    reaches = {}  # net -> nets it drives through one combinational cell
    for cell in netlist["cells"].values():
        if cell["type"].startswith(SEQUENTIAL):
            continue
        sides = {"input": [], "output": []}
        for port, bits in cell["connections"].items():
            sides[cell["port_directions"][port]] += [b for b in bits if isinstance(b, int)]
        for bit in sides["input"]:
            reaches.setdefault(bit, []).extend(sides["output"])

    outputs = {}
    for name, port in netlist["ports"].items():
        if port["direction"] == "output":
            for bit in port["bits"]:
                outputs.setdefault(bit, set()).add(name)
    found = []
    for name, port in netlist["ports"].items():
        if port["direction"] != "input":
            continue
        todo, seen = list(port["bits"]), set()
        while todo:
            bit = todo.pop()
            if bit not in seen:
                seen.add(bit)
                todo += reaches.get(bit, [])
        found += [f"{name} -> {o}" for o in sorted({o for bit in seen for o in outputs.get(bit, ())})]
    return found


def target(entry):
    """The module whose outputs must all be registered, or None."""
    promise = entry.get("registered")
    return entry["module"] if promise is True else promise


def main():
    lib = library()
    names = sys.argv[1:] or [n for n, entry in lib.items() if target(entry)]
    bad = 0
    for name in names:
        module = target(lib[name]) or lib[name]["module"]
        for path in comb_paths(module):
            print(f"{module}: combinational path {path}")
            bad += 1
    print(f"checked {len(names)} blocks for combinational input-to-output paths: {bad} found")
    sys.exit(bad > 0)


if __name__ == "__main__":
    main()
