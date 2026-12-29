"""A Python model of a register block, built from the same YAML."""

import sys

from common.build import ROOT

sys.path.insert(0, str(ROOT / "regen"))
import regen  # noqa: E402

OKAY, SLVERR = 0, 2


class RegisterModel:
    def __init__(self, path="regen/example.yaml"):
        self.map = regen.parse((ROOT / path).read_text(encoding="utf-8"))
        self.by_offset = {r.offset: r for r in self.map.registers}
        self.value = {r.offset: r.reset for r in self.map.registers}

    def write(self, addr, data, strb=0xF):
        """Returns the expected response."""
        reg = self.by_offset.get(addr & ~3)
        if reg is None or reg.access == "ro":
            return SLVERR
        mask = sum(0xFF << 8 * i for i in range(4) if strb >> i & 1) & sum(f.mask for f in reg.fields)
        old = self.value[reg.offset]
        self.value[reg.offset] = old & ~(data & mask) if reg.access == "w1c" else old & ~mask | data & mask
        return OKAY

    def read(self, addr):
        """Returns (response, data)."""
        reg = self.by_offset.get(addr & ~3)
        return (SLVERR, 0) if reg is None else (OKAY, self.value[reg.offset])
