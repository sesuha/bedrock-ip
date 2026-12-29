import random

import cocotb
import pytest
from cocotb.triggers import FallingEdge, First, ReadOnly, Timer

from common.build import record_checks, run
from common.stream import ValidReadySource, reset, start_clock
from common.wave import Wave

CLK_NS = 10


async def receive(dut, bit_ns):
    """Decode one frame knowing only the line and the baud rate."""
    await FallingEdge(dut.tx)
    await Timer(bit_ns // 2, unit="ns")
    assert dut.tx.value == 0, "start bit too short"
    byte = 0
    for i in range(8):
        await Timer(bit_ns, unit="ns")
        byte |= int(dut.tx.value) << i
    await Timer(bit_ns, unit="ns")
    assert dut.tx.value == 1, "no stop bit"
    return byte


async def start(dut):
    start_clock(dut.clk, CLK_NS)
    source = ValidReadySource(dut.clk, dut.s_valid, dut.s_ready, dut.s_data)
    await reset(dut.clk, dut.rst_n)
    cocotb.start_soon(source.run())
    return source, int(dut.CLKS_PER_BIT.value) * CLK_NS


@cocotb.test()
async def every_byte(dut):
    """Every value, back to back, in random order (a sample at the slow rate)."""
    source, bit_ns = await start(dut)
    items = random.sample(range(256), 256 if bit_ns < 1000 else 32)
    source.send(items)
    for item in items:
        got = await receive(dut, bit_ns)
        assert got == item, f"got {got:#04x}, expected {item:#04x}"
    record_checks("uart_tx", str(bit_ns), len(items))


@cocotb.test()
async def bit_width(dut):
    """Every bit of 0x55 lasts exactly CLKS_PER_BIT clocks."""
    source, bit_ns = await start(dut)
    source.send([0x55])
    await FallingEdge(dut.tx)
    for level in (0, 1, 0, 1, 0, 1, 0, 1, 0):  # start bit, then 1,0,1,0,...
        assert dut.tx.value == level
        await Timer(bit_ns - 1, unit="ns")
        assert dut.tx.value == level, "bit too short"
        await Timer(1, unit="ns")
        await ReadOnly()
        assert dut.tx.value != level, "bit too long"
        await Timer(1, unit="ps")


@cocotb.test()
async def idles_high(dut):
    """High in reset and while there is nothing to send."""
    start_clock(dut.clk, CLK_NS)
    dut.s_valid.value = 0
    dut.rst_n.value = 0
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    assert dut.tx.value == 1
    dut.rst_n.value = 1
    quiet = Timer(5000, unit="ns")
    assert await First(quiet, FallingEdge(dut.tx)) is quiet


@cocotb.test()
async def diagram(dut):
    """The byte 0x35, sampled once per bit."""
    source, _ = await start(dut)
    clks = int(dut.CLKS_PER_BIT.value)
    for _ in range(clks // 2):
        await FallingEdge(dut.clk)
    wave = Wave(dut.clk, [("s_ready", dut.s_ready), ("tx", dut.tx)], every=clks)
    task = cocotb.start_soon(wave.run())
    for _ in range(clks // 2):
        await FallingEdge(dut.clk)
    source.send([0x35])
    for _ in range(clks * 11):
        await FallingEdge(dut.clk)
    task.cancel()
    wave.save("uart_tx")


@pytest.mark.parametrize("clks_per_bit", [16, 234])
def test_uart_tx(clks_per_bit):
    run("bedrock_uart_tx", "test_uart_tx", {"CLKS_PER_BIT": clks_per_bit}, tag=f"_{clks_per_bit}")
