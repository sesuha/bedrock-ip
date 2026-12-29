import random

import cocotb
from cocotb.triggers import FallingEdge

from common.build import record_checks, run
from common.stream import cross_and_check, reset, start_clock
from common.wave import Wave

WIDTH = 8
TRANSFERS = 500


@cocotb.test()
@cocotb.parametrize(src_ns=[10.0, 3.0, 97.0], dst_ns=[13.7, 3.1, 101.0], stall=[0.0, 0.5])
async def random_values(dut, src_ns, dst_ns, stall):
    """Every value arrives once, in order, whatever the clock ratio."""
    items = [random.getrandbits(WIDTH) for _ in range(TRANSFERS)]
    board = await cross_and_check(dut, items, ("src_clk", "src_rst_n", src_ns),
                                  ("dst_clk", "dst_rst_n", dst_ns), stall, stall)
    record_checks("handshake_sync", f"{src_ns}_{dst_ns}_{stall}", board.checked)


@cocotb.test()
async def diagram(dut):
    """One value crossing, with equal clocks."""
    start_clock(dut.src_clk)
    start_clock(dut.dst_clk)
    dut.s_valid.value = 0
    dut.m_ready.value = 1
    dst = cocotb.start_soon(reset(dut.dst_clk, dut.dst_rst_n))
    await reset(dut.src_clk, dut.src_rst_n)
    await dst
    await FallingEdge(dut.src_clk)
    wave = Wave(dut.src_clk, [
        ("s_valid", dut.s_valid), ("s_ready", dut.s_ready), ("s_data", dut.s_data, dut.s_valid), ("req", dut.req),
        ("m_valid", dut.m_valid), ("m_ready", dut.m_ready), ("m_data", dut.m_data, dut.m_valid), ("ack", dut.ack)])
    task = cocotb.start_soon(wave.run())
    for valid in (0, 1, 0, 0, 0, 0, 0, 0):
        dut.s_valid.value = valid
        dut.s_data.value = 0xA0
        await FallingEdge(dut.src_clk)
    task.cancel()
    wave.save("handshake_sync")


def test_handshake_sync():
    run("bedrock_handshake_sync", "test_handshake_sync", {"WIDTH": WIDTH})
