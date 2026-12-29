import random

import cocotb
import pytest
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from common.build import record_checks, run
from common.stream import reset, start_clock

CLK_NS = 10


class Line:
    """A UART sender with its own idea of the baud rate."""

    def __init__(self, dut, mismatch=0.0):
        self.dut = dut
        self.bit_ps = round(int(dut.CLKS_PER_BIT.value) * CLK_NS * 1000 * (1 + mismatch))

    async def level(self, value, bits=1.0):
        self.dut.rx.value = value
        await Timer(round(self.bit_ps * bits), unit="ps")

    async def send(self, byte, stop=1):
        await self.level(0)
        for i in range(8):
            await self.level(byte >> i & 1)
        await self.level(stop)
        self.dut.rx.value = 1


async def start(dut):
    start_clock(dut.clk, CLK_NS)
    dut.rx.value = 1
    await reset(dut.clk, dut.rst_n)
    frames = []

    async def collect():
        while True:
            await RisingEdge(dut.rx_valid)
            await FallingEdge(dut.clk)
            frames.append((dut.rx_data.value.to_unsigned(), int(dut.rx_frame_err.value)))
            await FallingEdge(dut.clk)
            assert not dut.rx_valid.value, "rx_valid lasted more than one cycle"

    cocotb.start_soon(collect())
    await Timer(503, unit="ns")  # not aligned with the clock
    return frames


@cocotb.test()
@cocotb.parametrize(mismatch=[-0.02, 0.0, 0.02])
async def every_byte(dut, mismatch):
    """All 256 values back to back from a sender up to 2% off."""
    frames = await start(dut)
    line = Line(dut, mismatch)
    items = random.sample(range(256), 256)
    for item in items:
        await line.send(item)
    await line.level(1, 2)
    assert frames == [(item, 0) for item in items]
    record_checks("uart_rx", f"{dut.CLKS_PER_BIT.value}_{mismatch}", len(items))


@cocotb.test()
@cocotb.parametrize(mismatch=[-0.08, 0.08])
async def too_far_off(dut, mismatch):
    """At 8% the samples slide out of their bits, so most bytes must fail.

    The error grows by 0.08 bit per bit. It passes half a bit between data bits
    4 and 5, so a byte only survives if its last bits happen to be equal.
    """
    frames = await start(dut)
    line = Line(dut, mismatch)
    good = 0
    for item in range(256):
        frames.clear()
        await line.send(item)
        await line.level(1, 12)  # let the receiver finish and find the idle line
        good += frames == [(item, 0)]
    assert good <= 64, f"{good} of 256 bytes survived an 8% mismatch"


@cocotb.test()
async def glitch_ignored(dut):
    """A low pulse shorter than half a bit isn't a start bit."""
    frames = await start(dut)
    line = Line(dut)
    for width in (0.05, 0.2, 0.4):
        await line.level(0, width)
        await line.level(1, 12)
    assert frames == []
    await line.send(0x3C)
    await line.level(1, 1)
    assert frames == [(0x3C, 0)]


@cocotb.test()
async def missing_stop_bit(dut):
    """Flagged once, even if the line stays low, and the next byte is fine."""
    frames = await start(dut)
    line = Line(dut)
    await line.send(0x5A, stop=0)
    await line.level(1, 2)
    assert frames == [(0x5A, 1)]
    frames.clear()
    await line.level(0, 40)  # a break
    await line.level(1, 2)
    assert frames == [(0x00, 1)]
    frames.clear()
    await line.send(0xC3)
    await line.level(1, 1)
    assert frames == [(0xC3, 0)]


@pytest.mark.parametrize("clks_per_bit", [64, 234])
def test_uart_rx(clks_per_bit):
    run("bedrock_uart_rx", "test_uart_rx", {"CLKS_PER_BIT": clks_per_bit}, tag=f"_{clks_per_bit}")
