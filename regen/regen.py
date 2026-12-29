#!/usr/bin/env python3
"""Generate a register block from a YAML description.

From one file it writes:
  rtl/bedrock_<name>_regs.sv    register core with a simple internal port
  regen/<name>_regs.h           C header
  fpga/host/<name>_regs.py      the same constants for Python
  docs/<name>-regs.md           register table

The core knows nothing about buses: bedrock_apb_slave and bedrock_axil_slave
are two front ends for the same port, and they are not generated.

Usage: regen.py [--check] [map.yaml]
  --check   write nothing; fail if a generated file is missing or stale
"""

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
WIDTH = 32


class MapError(ValueError):
    """The register description is wrong; the message says where and why."""


@dataclass
class Field:
    name: str
    high: int
    low: int

    @property
    def width(self):
        return self.high - self.low + 1

    @property
    def mask(self):
        return ((1 << self.width) - 1) << self.low


@dataclass
class Register:
    name: str
    offset: int
    access: str
    reset: int = 0
    description: str = ""
    fields: list = field(default_factory=list)


@dataclass
class Map:
    name: str
    registers: list
    address_bits: int           # width of a byte address
    source: str = ""


def _check(condition, message):
    if not condition:
        raise MapError(message)


def _identifier(value, where):
    _check(isinstance(value, str) and re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", value),
           f"{where}: {value!r} isn't a valid name")
    return value


def _keys(entry, allowed, where):
    _check(isinstance(entry, dict), f"{where}: expected a mapping")
    unknown = set(entry) - set(allowed)
    _check(not unknown, f"{where}: unknown key {', '.join(sorted(map(str, unknown)))}")


def _integer(value, where):
    _check(isinstance(value, int) and not isinstance(value, bool) and value >= 0,
           f"{where}: expected a non-negative integer, got {value!r}")
    return value


def parse(text, source=""):
    """Read and validate a register map. Raises MapError on any mistake."""
    top = yaml.safe_load(text)
    _keys(top, ["name", "address_bits", "registers"], "top level")
    name = _identifier(top.get("name"), "name")
    _check(top.get("registers"), "registers: at least one is needed")

    registers = []
    for i, entry in enumerate(top["registers"]):
        _keys(entry, ["name", "offset", "access", "reset", "description", "fields"], f"register {i}")
        reg = _identifier(entry.get("name"), f"register {i}")
        offset = _integer(entry.get("offset"), f"{reg}.offset")
        _check(offset % 4 == 0, f"{reg}: offset {offset:#x} isn't a multiple of 4")
        access = entry.get("access")
        _check(access in ("rw", "ro", "w1c"), f"{reg}: access must be rw, ro or w1c, not {access!r}")
        _check(access == "rw" or "reset" not in entry, f"{reg}: only rw registers have a reset value")
        reset = _integer(entry.get("reset", 0), f"{reg}.reset")

        fields = []
        _check(isinstance(entry.get("fields"), dict) and entry["fields"], f"{reg}: needs at least one field")
        for fname, bits in entry["fields"].items():
            where = f"{reg}.{fname}"
            _identifier(fname, reg)
            match = re.fullmatch(r"(\d+)(?::(\d+))?", str(bits))
            _check(match, f"{where}: bits must look like \"3\" or \"7:4\", not {bits!r}")
            high = int(match[1])
            low = int(match[2]) if match[2] else high
            _check(high >= low, f"{where}: write the high bit first, as {low}:{high}")
            _check(high < WIDTH, f"{where}: bit {high} is outside a {WIDTH}-bit register")
            new = Field(fname, high, low)
            for old in fields:
                _check(not old.mask & new.mask, f"{reg}: fields {old.name} and {fname} overlap")
                _check(old.name.lower() != fname.lower(), f"{reg}: field {fname} appears twice")
            fields.append(new)
        fields.sort(key=lambda f: f.low)
        used = sum(f.mask for f in fields)
        _check(reset & ~used == 0, f"{reg}: reset {reset:#x} sets bits that belong to no field")

        for old in registers:
            _check(old.offset != offset, f"{old.name} and {reg} are both at offset {offset:#x}")
            _check(old.name.lower() != reg.lower(), f"register {reg} appears twice")
        registers.append(Register(reg, offset, access, reset, entry.get("description", ""), fields))
    registers.sort(key=lambda r: r.offset)
    needed = max(3, (registers[-1].offset + 3).bit_length())
    bits = _integer(top.get("address_bits", needed), "address_bits")
    _check(needed <= bits <= 32, f"address_bits: {registers[-1].name} at {registers[-1].offset:#x} needs {needed}")
    return Map(name, registers, bits, source)


def to_sv(m):
    bits = m.address_bits
    aw = bits - 2
    word = lambda r: f"{aw}'h{r.offset // 4:X}"
    sig = lambda r, f: f"{r.name}_{f.name}".lower()
    vec = lambda f: f"[{f.width - 1}:0] " if f.width > 1 else ""
    rng = lambda f: f"[{f.high}:{f.low}]" if f.width > 1 else f"[{f.low}]"

    ports = []
    for r in m.registers:
        ports.append((None, f"{r.name} ({r.access})"))
        for f in r.fields:
            if r.access == "ro":
                ports.append((f"input  logic {vec(f)}{sig(r, f)}", ""))
            elif r.access == "w1c":
                ports.append((f"input  logic {vec(f)}{sig(r, f)}_set", ""))
                ports.append((f"output logic {vec(f)}{sig(r, f)}", ""))
            else:
                ports.append((f"output logic {vec(f)}{sig(r, f)}", ""))
    last = max(i for i, (decl, _) in enumerate(ports) if decl)
    port_text = "\n".join(f"    // {note}" if decl is None else f"    {decl}{',' if i != last else ''}"
                          for i, (decl, note) in enumerate(ports))

    out = f"""// Generated by regen/regen.py from {m.source}. Don't edit by hand.
//
// Writes take effect on the clock edge with wr_en high. Reads are combinational
// and have no side effects. wr_err and rd_err flag an address with no register,
// or a write to a read-only one. If hardware sets a w1c bit in the same cycle
// that software clears it, the bit stays set, so no event is ever lost.
module bedrock_{m.name}_regs (
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic        clk,
    input  logic        rst_n,          // synchronous, active-low

    input  logic        wr_en,
    input  logic [{bits - 1}:2]  wr_addr,        // byte address without its two low bits
    input  logic [31:0] wr_data,        // bits outside every field are ignored
    input  logic [3:0]  wr_strb,        // one per byte
    /* verilator lint_on UNUSEDSIGNAL */
    output logic        wr_err,
    input  logic [{bits - 1}:2]  rd_addr,
    output logic [31:0] rd_data,
    output logic        rd_err,

{port_text}
);
    /* verilator lint_off UNUSEDSIGNAL */
    wire [31:0] mask = {{{{8{{wr_strb[3]}}}}, {{8{{wr_strb[2]}}}}, {{8{{wr_strb[1]}}}}, {{8{{wr_strb[0]}}}}}};
    /* verilator lint_on UNUSEDSIGNAL */
"""
    for r in m.registers:
        if r.access == "ro":
            continue
        out += f"\n    // {r.name}\n    always_ff @(posedge clk) begin\n        if (!rst_n) begin\n"
        for f in r.fields:
            value = (r.reset & f.mask) >> f.low
            out += f"            {sig(r, f)} <= {f.width}'h{value:X};\n"
        if r.access == "rw":
            out += f"        end else if (wr_en && wr_addr == {word(r)}) begin\n"
            for f in r.fields:
                s, b = sig(r, f), rng(f)
                out += f"            {s} <= ({s} & ~mask{b}) | (wr_data{b} & mask{b});\n"
        else:
            out += "        end else begin\n"
            for f in r.fields:
                s, b = sig(r, f), rng(f)
                clear = f"({{{f.width}{{wr_en && wr_addr == {word(r)}}}}} & wr_data{b} & mask{b})"
                out += f"`ifdef BUG_REGS_CLEAR_WINS\n            {s} <= ({s} | {s}_set) & ~{clear};\n"
                out += f"`else\n            {s} <= ({s} & ~{clear}) | {s}_set;\n`endif\n"
        out += "        end\n    end\n"

    writable = [r for r in m.registers if r.access != "ro"]
    out += "\n    always_comb begin\n        case (wr_addr)\n"
    if writable:
        out += f"            {', '.join(word(r) for r in writable)}: wr_err = 1'b0;\n"
    out += "            default: wr_err = 1'b1;\n        endcase\n    end\n"

    out += "\n    always_comb begin\n        rd_data = '0;\n        rd_err  = 1'b0;\n        case (rd_addr)\n"
    for r in m.registers:
        out += f"            {word(r)}: begin   // {r.name}\n"
        for f in r.fields:
            out += f"                rd_data{rng(f)} = {sig(r, f)};\n"
        out += "            end\n"
    out += "            default: rd_err = 1'b1;\n        endcase\n    end\nendmodule\n"
    return out


def constants(m):
    """(name, value) pairs shared by the C and Python outputs."""
    for r in m.registers:
        prefix = f"{m.name}_{r.name}".upper()
        yield f"{prefix}_OFFSET", r.offset
        for f in r.fields:
            yield f"{prefix}_{f.name.upper()}_SHIFT", f.low
            yield f"{prefix}_{f.name.upper()}_MASK", f.mask


def to_c(m):
    guard = f"BEDROCK_{m.name.upper()}_REGS_H"
    lines = [f"/* Generated by regen/regen.py from {m.source}. Don't edit by hand. */", f"#ifndef {guard}",
             f"#define {guard}", ""]
    lines += [f"#define {name} 0x{value:X}u" for name, value in constants(m)]
    return "\n".join(lines + ["", f"#endif /* {guard} */"]) + "\n"


def to_python(m):
    lines = [f'"""Generated by regen/regen.py from {m.source}. Don\'t edit by hand."""', ""]
    return "\n".join(lines + [f"{name} = 0x{value:X}" for name, value in constants(m)]) + "\n"


def to_markdown(m):
    out = f"# Register map: {m.name}\n\nGenerated by `make regen` from `{m.source}`; don't edit by hand.\n\n"
    out += "| Offset | Register | Access | Reset | Bits | Field | Description |\n|---|---|---|---|---|---|---|\n"
    for r in m.registers:
        for i, f in enumerate(r.fields):
            bits = f"{f.high}:{f.low}" if f.width > 1 else f"{f.low}"
            first = (f"0x{r.offset:02X}", f"`{r.name}`", r.access, f"0x{r.reset:X}" if r.access != "ro" else "live")
            left = first if i == 0 else ("",) * 4
            out += f"| {' | '.join(left)} | {bits} | `{f.name}` | {r.description if i == 0 else ''} |\n"
    out += """
Bits that belong to no field read as 0 and ignore writes. Access to an address
with no register, or a write to an `ro` register, returns a bus error.

`w1c`: hardware sets the bit, software clears it by writing 1. If both happen in
the same cycle the bit stays set, so no event is lost.
"""
    return out


def outputs(m):
    return {
        f"rtl/bedrock_{m.name}_regs.sv": to_sv(m),
        f"regen/{m.name}_regs.h": to_c(m),
        f"fpga/host/{m.name}_regs.py": to_python(m),
        f"docs/{m.name}-regs.md": to_markdown(m),
    }


def main(argv):
    check = "--check" in argv
    paths = [a for a in argv if a != "--check"] or ["regen/example.yaml"]
    stale = 0
    for path in paths:
        try:
            m = parse((ROOT / path).read_text(encoding="utf-8"), path)
        except MapError as error:
            sys.exit(f"{path}: {error}")
        for name, text in outputs(m).items():
            target = ROOT / name
            if check:
                if not target.exists() or target.read_text(encoding="utf-8") != text:
                    print(f"{name} is stale: run `make regen`")
                    stale += 1
            else:
                target.write_text(text, encoding="utf-8", newline="\n")
                print(f"wrote {name}")
    if check and not stale:
        print("generated register files are up to date")
    return stale > 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
