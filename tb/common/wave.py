"""Text timing diagrams, captured from a running simulation.

The diagrams in docs/ come from here, so they show what the RTL really does.
Each column is what the next rising edge will see.
"""

import os

from cocotb.triggers import FallingEdge, ReadOnly

from common.build import ROOT


class Wave:
    def __init__(self, clk, signals, every=1):
        """signals: list of (label, handle) or (label, handle, valid_handle).

        A data signal with a valid_handle is left blank while valid is low.
        `every` samples only each n-th clock, for slow signals like a UART line.
        """
        self.clk = clk
        self.every = every
        self.signals = [(s + (None,))[:3] for s in signals]
        self.rows = {label: [] for label, *_ in self.signals}

    async def run(self):
        """Start this on a falling edge."""
        while True:
            await ReadOnly()
            for label, handle, valid in self.signals:
                if valid is not None and not valid.value:
                    cell = ""
                elif not handle.value.is_resolvable:
                    cell = "x"
                elif len(handle) == 1:
                    cell = "-" if handle.value else "_"
                else:
                    cell = f"{handle.value.to_unsigned():X}"
                self.rows[label].append(cell)
            for _ in range(self.every):
                await FallingEdge(self.clk)

    def text(self):
        first = "cycle" if self.every == 1 else "bit"
        width = max(len(label) for label in [first, *self.rows])
        count = len(next(iter(self.rows.values())))
        column = max(4, 2 + max(len(cell) for cells in self.rows.values() for cell in cells))
        lines = [first.ljust(width) + " |" + "|".join(str(i).center(column) for i in range(count)) + "|"]
        for label, cells in self.rows.items():
            drawn = (cell * column if cell in ("-", "_") else cell.center(column) for cell in cells)
            lines.append(label.ljust(width) + " |" + "|".join(drawn) + "|")
        return "\n".join(lines) + "\n"

    def save(self, name):
        out = ROOT / os.getenv("BEDROCK_BUILD", "build") / "waves"
        out.mkdir(parents=True, exist_ok=True)
        (out / f"{name}.txt").write_text(self.text())
