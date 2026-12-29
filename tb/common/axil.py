"""AXI4-Lite master for tests: five independent channels, each with its own stalls."""

import cocotb
from cocotb.triggers import FallingEdge

from common.stream import ValidReadySink, ValidReadySource


class AxilMaster:
    def __init__(self, dut, stall=0.0, prefix="s_axil"):
        s = lambda name: getattr(dut, f"{prefix}_{name}")
        ch = lambda c: (dut.clk, s(f"{c}valid"), s(f"{c}ready"))
        self.clk = dut.clk
        self.aw = ValidReadySource(*ch("aw"), s("awaddr"), stall)
        self.w = ValidReadySource(*ch("w"), [s("wdata"), s("wstrb")], stall)
        self.b = ValidReadySink(*ch("b"), s("bresp"), stall)
        self.ar = ValidReadySource(*ch("ar"), s("araddr"), stall)
        self.r = ValidReadySink(*ch("r"), [s("rresp"), s("rdata")], stall)
        s("awprot").value = 0
        s("arprot").value = 0

    def start(self):
        for channel in (self.aw, self.w, self.b, self.ar, self.r):
            cocotb.start_soon(channel.run())

    async def _wait(self, sink, what):
        for _ in range(500):
            if sink.received:
                return sink.received.popleft()
            await FallingEdge(self.clk)
        raise AssertionError(f"no {what} response")

    async def write(self, addr, data, strb=0xF):
        self.aw.send([addr])
        self.w.send([(data, strb)])
        return await self._wait(self.b, "write")

    async def read(self, addr):
        self.ar.send([addr])
        return await self._wait(self.r, "read")
