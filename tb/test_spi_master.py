import random

import cocotb
import pytest
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer

from common.build import record_checks, run
from common.stream import reset, start_clock
from common.wave import Wave

# (cpol, cpha) for modes 0 to 3, with the edge on which data is sampled.
MODES = {0: (0, 0, "rising"), 1: (0, 1, "falling"), 2: (1, 0, "falling"), 3: (1, 1, "rising")}


class Slave:
    """Looks only at the pins. Answers each bit on the edge that doesn't sample."""

    def __init__(self, dut, mode, replies):
        self.dut = dut
        _, self.cpha, self.sample_edge = MODES[mode]
        self.replies = list(replies)
        self.bursts = []  # the words received in each cs_n low period

    async def run(self):
        dut = self.dut
        rising, falling = RisingEdge(dut.sck), FallingEdge(dut.sck)
        sample, shift = (rising, falling) if self.sample_edge == "rising" else (falling, rising)
        released = RisingEdge(dut.cs_n)
        while True:
            await FallingEdge(dut.cs_n)
            bits_in, bits_out = [], [r >> i & 1 for r in self.replies for i in reversed(range(8))]
            if not self.cpha:  # the first sample comes before the first shift
                dut.miso.value = bits_out.pop(0)
            while True:
                event = await First(sample, shift, released)
                if event is released:
                    break
                if event is sample:
                    bits_in.append(int(dut.mosi.value))
                elif bits_out:
                    dut.miso.value = bits_out.pop(0)
            assert len(bits_in) % 8 == 0, f"{len(bits_in)} bits in a burst"
            words = [int("".join(map(str, bits_in[i:i + 8])), 2) for i in range(0, len(bits_in), 8)]
            self.bursts.append(words)
            self.replies = self.replies[len(words):]


async def start(dut, mode):
    start_clock(dut.clk)
    dut.cpol.value, dut.cpha.value = MODES[mode][:2]
    dut.s_valid.value = 0
    dut.s_last.value = 0
    dut.miso.value = 0
    await reset(dut.clk, dut.rst_n)
    await FallingEdge(dut.clk)


@cocotb.test()
@cocotb.parametrize(mode=[0, 1, 2, 3])
async def bursts(dut, mode):
    """Random bursts, full duplex, against the pin-level slave."""
    await start(dut, mode)
    sent = [[random.getrandbits(8) for _ in range(random.randrange(1, 6))] for _ in range(60)]
    count = sum(map(len, sent))
    replies = [random.getrandbits(8) for _ in range(count)]
    slave = Slave(dut, mode, replies)
    cocotb.start_soon(slave.run())
    received = []

    async def collect():
        while True:
            await FallingEdge(dut.clk)
            if dut.rx_valid.value:
                received.append(dut.rx_data.value.to_unsigned())

    cocotb.start_soon(collect())
    for burst in sent:
        for i, word in enumerate(burst):
            while random.random() < 0.3:
                await FallingEdge(dut.clk)
            dut.s_valid.value = 1
            dut.s_data.value = word
            dut.s_last.value = int(i == len(burst) - 1)
            while not dut.s_ready.value:
                await FallingEdge(dut.clk)
            await FallingEdge(dut.clk)
            dut.s_valid.value = 0
    await Timer(5, unit="us")
    assert dut.cs_n.value == 1 and dut.sck.value == MODES[mode][0]
    assert slave.bursts == sent
    assert received == replies
    record_checks("spi_master", f"{dut.CLKS_PER_HALF.value}_{mode}", count)


@cocotb.test()
@cocotb.parametrize(mode=[0, 1])
async def diagram(dut, mode):
    await start(dut, mode)
    wave = Wave(dut.clk, [("cs_n", dut.cs_n), ("sck", dut.sck), ("mosi", dut.mosi)])
    task = cocotb.start_soon(wave.run())
    dut.s_valid.value, dut.s_data.value, dut.s_last.value = 1, 0xA6, 1
    await FallingEdge(dut.clk)
    dut.s_valid.value = 0
    for _ in range(20):
        await FallingEdge(dut.clk)
    task.cancel()
    if int(dut.CLKS_PER_HALF.value) == 1:
        wave.save(f"spi_mode{mode}")


@pytest.mark.parametrize("clks_per_half", [1, 2, 5])
def test_spi_master(clks_per_half):
    run("bedrock_spi_master", "test_spi_master", {"CLKS_PER_HALF": clks_per_half}, tag=f"_{clks_per_half}")
