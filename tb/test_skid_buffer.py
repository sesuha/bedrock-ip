import random

import cocotb
from cocotb.triggers import FallingEdge

from common.build import record_checks, run
from common.stream import reset, send_and_check, start_clock
from common.wave import Wave

WIDTH = 8
TRANSFERS = 10_000


@cocotb.test()
@cocotb.parametrize(stall_in=[0.0, 0.5, 0.9], stall_out=[0.0, 0.5, 0.9])
async def random_traffic(dut, stall_in, stall_out):
    """Every item comes out once, in order, at any mix of stall rates."""
    items = [random.getrandbits(WIDTH) for _ in range(TRANSFERS)]
    board, gaps = await send_and_check(dut, items, stall_in, stall_out)
    if stall_in == stall_out == 0.0:
        assert gaps <= 2, f"{gaps} idle cycles at full rate"
    record_checks("skid_buffer", f"{stall_in}_{stall_out}", board.checked)


@cocotb.test()
async def diagram(dut):
    """A steady stream in which m_ready drops for one cycle."""
    start_clock(dut.clk)
    dut.s_valid.value = 0
    dut.m_ready.value = 1
    await reset(dut.clk, dut.rst_n)
    wave = Wave(dut.clk, [
        ("s_valid", dut.s_valid), ("s_ready", dut.s_ready), ("s_data", dut.s_data, dut.s_valid),
        ("m_valid", dut.m_valid), ("m_ready", dut.m_ready), ("m_data", dut.m_data, dut.m_valid)])
    task = cocotb.start_soon(wave.run())
    for s_data, m_ready in [(0xA0, 1), (0xA1, 1), (0xA2, 0), (0xA3, 1), (0xA3, 1), (0xA4, 1), (None, 1), (None, 1)]:
        dut.s_valid.value = int(s_data is not None)
        dut.s_data.value = s_data or 0
        dut.m_ready.value = m_ready
        await FallingEdge(dut.clk)
    task.cancel()
    wave.save("skid_buffer")


def test_skid_buffer():
    run("bedrock_skid_buffer", "test_skid_buffer", {"WIDTH": WIDTH})
