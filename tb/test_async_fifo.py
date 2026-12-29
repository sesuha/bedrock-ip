import random

import cocotb
from cocotb.triggers import FallingEdge, ReadOnly, Timer

from common.build import record_checks, run
from common.stream import ValidReadySource, cross_and_check, reset, start_clock
from common.wave import Wave

WIDTH, DEPTH = 8, 16
TRANSFERS = 2_000


@cocotb.test()
@cocotb.parametrize(wclk_ns=[10.0, 3.0, 41.0], rclk_ns=[13.7, 3.1, 43.0], stall=[(0.0, 0.0), (0.5, 0.0), (0.0, 0.9)])
async def random_traffic(dut, wclk_ns, rclk_ns, stall):
    """Every item crosses once, in order, at unrelated clock periods."""
    items = [random.getrandbits(WIDTH) for _ in range(TRANSFERS)]
    board = await cross_and_check(dut, items, ("wclk", "wrst_n", wclk_ns), ("rclk", "rrst_n", rclk_ns), *stall)
    record_checks("async_fifo", f"{wclk_ns}_{rclk_ns}_{stall}", board.checked)


@cocotb.test()
async def read_clock_stops(dut):
    """The writer sees a full FIFO and stalls; nothing is lost."""
    start_clock(dut.wclk, 10)
    dut.rclk.value = 0
    dut.rrst_n.value = 0
    dut.m_ready.value = 0
    source = ValidReadySource(dut.wclk, dut.s_valid, dut.s_ready, dut.s_data)
    await reset(dut.wclk, dut.wrst_n)
    dut.rrst_n.value = 1
    items = list(range(100, 100 + DEPTH + 5))
    source.send(items)
    cocotb.start_soon(source.run())
    await Timer(1, unit="us")
    assert not dut.s_ready.value and dut.w_level.value.to_unsigned() == DEPTH
    assert not dut.m_valid.value  # the reader can't know until its clock runs

    start_clock(dut.rclk, 13.7)
    dut.m_ready.value = 1
    got = []
    for _ in range(200):
        await FallingEdge(dut.rclk)
        await ReadOnly()
        if dut.m_valid.value:
            got.append(dut.m_data.value.to_unsigned())
    assert got == items


@cocotb.test()
async def diagram(dut):
    """Three items crossing, with equal clocks."""
    start_clock(dut.wclk)
    start_clock(dut.rclk)
    dut.s_valid.value = 0
    dut.m_ready.value = 0
    dst = cocotb.start_soon(reset(dut.rclk, dut.rrst_n))
    await reset(dut.wclk, dut.wrst_n)
    await dst
    await FallingEdge(dut.wclk)
    wave = Wave(dut.wclk, [
        ("s_valid", dut.s_valid), ("s_data", dut.s_data, dut.s_valid), ("w_level", dut.w_level),
        ("m_valid", dut.m_valid), ("m_ready", dut.m_ready), ("m_data", dut.m_data, dut.m_valid),
        ("r_level", dut.r_level)])
    task = cocotb.start_soon(wave.run())
    for cycle in range(13):
        dut.s_valid.value = int(1 <= cycle <= 3)
        dut.s_data.value = 0xA0 + cycle - 1 if cycle else 0
        dut.m_ready.value = int(cycle >= 6)
        await FallingEdge(dut.wclk)
    task.cancel()
    wave.save("async_fifo")


def test_async_fifo():
    run("bedrock_async_fifo", "test_async_fifo", {"WIDTH": WIDTH, "DEPTH": DEPTH})
