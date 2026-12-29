import random

import cocotb
from cocotb.triggers import FallingEdge, ReadOnly

from common.build import record_checks, run
from common.stream import Scoreboard, ValidReadySink, ValidReadySource, reset, start_clock
from common.wave import Wave

WIDTH, DEPTH = 8, 16
TRANSFERS = 10_000


async def start(dut, stall_in, stall_out):
    start_clock(dut.clk)
    source = ValidReadySource(dut.clk, dut.s_valid, dut.s_ready, dut.s_data, stall_in)
    sink = ValidReadySink(dut.clk, dut.m_valid, dut.m_ready, dut.m_data, stall_out)
    await reset(dut.clk, dut.rst_n)
    cocotb.start_soon(source.run())
    cocotb.start_soon(sink.run())
    return source, sink


@cocotb.test()
@cocotb.parametrize(stall_in=[0.0, 0.5, 0.9], stall_out=[0.0, 0.5, 0.9])
async def random_traffic(dut, stall_in, stall_out):
    """Every item comes out once, in order, at any mix of stall rates."""
    items = [random.getrandbits(WIDTH) for _ in range(TRANSFERS)]
    source, sink = await start(dut, stall_in, stall_out)
    source.send(items)
    board = Scoreboard(items)
    gaps = await board.drain(dut.clk, sink, TRANSFERS * 15)
    if stall_in == stall_out == 0.0:
        assert gaps <= 2, f"{gaps} idle cycles at full rate"
    record_checks("sync_fifo", f"{stall_in}_{stall_out}", board.checked)


@cocotb.test()
async def fill_and_drain(dut):
    """Fill it, check that one more is refused, then empty it."""
    start_clock(dut.clk)
    dut.s_valid.value = 0
    dut.m_ready.value = 0
    await reset(dut.clk, dut.rst_n)
    for i in range(DEPTH):
        assert dut.level.value.to_unsigned() == i
        dut.s_valid.value = 1
        dut.s_data.value = i
        await ReadOnly()
        assert dut.s_ready.value
        await FallingEdge(dut.clk)
    dut.s_data.value = 0xEE  # offered while full: must be refused
    for _ in range(3):
        await ReadOnly()
        assert not dut.s_ready.value and dut.level.value.to_unsigned() == DEPTH
        await FallingEdge(dut.clk)
    dut.s_valid.value = 0
    dut.m_ready.value = 1
    for i in range(DEPTH):
        await ReadOnly()
        assert dut.m_valid.value and dut.m_data.value.to_unsigned() == i
        await FallingEdge(dut.clk)
    assert not dut.m_valid.value and dut.level.value.to_unsigned() == 0


@cocotb.test()
async def diagram(dut):
    """Three writes, then reads that overlap the last write."""
    start_clock(dut.clk)
    dut.s_valid.value = 0
    dut.m_ready.value = 0
    await reset(dut.clk, dut.rst_n)
    wave = Wave(dut.clk, [
        ("s_valid", dut.s_valid), ("s_ready", dut.s_ready), ("s_data", dut.s_data, dut.s_valid),
        ("m_valid", dut.m_valid), ("m_ready", dut.m_ready), ("m_data", dut.m_data, dut.m_valid),
        ("level", dut.level)])
    task = cocotb.start_soon(wave.run())
    for s_valid, s_data, m_ready in [(0, 0, 0), (1, 0xA0, 0), (1, 0xA1, 0), (1, 0xA2, 1),
                                     (0, 0, 1), (0, 0, 0), (0, 0, 1), (0, 0, 1)]:
        dut.s_valid.value, dut.s_data.value, dut.m_ready.value = s_valid, s_data, m_ready
        await FallingEdge(dut.clk)
    task.cancel()
    wave.save("sync_fifo")


def test_sync_fifo():
    run("bedrock_sync_fifo", "test_sync_fifo", {"WIDTH": WIDTH, "DEPTH": DEPTH})
