"""The register generator itself: what it must reject, and what it emits."""

import subprocess
import sys

import pytest

from common.build import ROOT

sys.path.insert(0, str(ROOT / "regen"))
import regen  # noqa: E402


def one(name="A", offset="0", access="rw", extra="", fields='{x: "0"}'):
    return f"  - {{name: {name}, offset: {offset}, access: {access}, {extra} fields: {fields}}}\n"


def text(*registers, top="name: t\n"):
    return top + "registers:\n" + "".join(registers)


@pytest.mark.parametrize("yaml, message", [
    (text(one("A"), one("B")), "both at offset"),
    (text(one(offset="2")), "multiple of 4"),
    (text(one(offset="-4")), "non-negative"),
    (text(one(fields='{x: "3:0", y: "2"}')), "overlap"),
    (text(one(fields='{x: "0:3"}')), "high bit first"),
    (text(one(fields='{x: "32"}')), "outside"),
    (text(one(fields='{x: "a"}')), "must look like"),
    (text(one(fields="{}")), "at least one field"),
    (text(one(extra="reset: 2,")), "belong to no field"),
    (text(one(access="ro", extra="reset: 1,")), "only rw"),
    (text(one(access="wo")), "access must be"),
    (text(one("A"), one("a", "4")), "appears twice"),
    (text(one("1A")), "valid name"),
    (text(one(extra="ofset: 4,")), "unknown key"),
    (text(one(offset="0x40"), top="name: t\naddress_bits: 4\n"), "address_bits"),
    ("name: t\n", "at least one"),
])
def test_rejects(yaml, message):
    with pytest.raises(regen.MapError, match=message):
        regen.parse(yaml)


def test_checked_in_files_are_current():
    assert not regen.main(["--check"])


def test_other_maps_make_clean_rtl(tmp_path):
    """Shapes the example doesn't have: wide w1c, full-width ro, one register."""
    maps = [
        text(one("WIDE", "0", "w1c", fields='{bits: "31:0"}'), one("IN", "0x20", "ro", fields='{all: "31:0"}'),
             one("MIX", "0x3C", "rw", "reset: 0x80000001,", '{top: "31", low: "3:0"}')),
        text(one("ONLY", "0", "ro")),
    ]
    for i, yaml in enumerate(maps):
        m = regen.parse(yaml.replace("name: t", f"name: t{i}"))
        path = tmp_path / f"bedrock_t{i}_regs.sv"
        path.write_text(regen.to_sv(m))
        subprocess.run(["verilator", "--lint-only", "--quiet", "-Wall", "-sv", str(path)], check=True)


def test_c_header(tmp_path):
    """The header compiles, and agrees with the map."""
    m = regen.parse((ROOT / "regen" / "example.yaml").read_text())
    (tmp_path / "regs.h").write_text(regen.to_c(m))
    names = [name for name, _ in regen.constants(m)]
    prints = "".join(f'printf("%u\\n", {name});' for name in names)
    (tmp_path / "t.c").write_text(f'#include <stdio.h>\n#include "regs.h"\nint main(void){{{prints}return 0;}}\n')
    subprocess.run(["gcc", "-Wall", "-Werror", "-o", str(tmp_path / "t"), str(tmp_path / "t.c")], check=True)
    out = subprocess.run([str(tmp_path / "t")], capture_output=True, text=True, check=True).stdout
    assert [int(line) for line in out.split()] == [value for _, value in regen.constants(m)]
