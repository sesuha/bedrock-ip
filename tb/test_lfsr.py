import cocotb
import pytest
from cocotb.triggers import FallingEdge

from common.build import record_checks, run
from common.stream import reset, start_clock

# Maximal-length taps from the standard tables, counted from 1.
TAPS = {8: (8, 6, 5, 4), 16: (16, 15, 13, 4)}


@cocotb.test()
async def full_period(dut):
    """Matches a Python model and visits every non-zero state exactly once."""
    width = len(dut.state)
    taps = TAPS[width]
    start_clock(dut.clk)
    dut.en.value = 1
    await reset(dut.clk, dut.rst_n)
    first = model = dut.state.value.to_unsigned()
    period = 0
    while True:
        await FallingEdge(dut.clk)
        bit = 0
        for tap in taps:
            bit ^= model >> (tap - 1) & 1
        model = (model << 1 | bit) & ((1 << width) - 1)
        got = dut.state.value.to_unsigned()
        assert got == model, f"step {period}: got {got:#x}, expected {model:#x}"
        period += 1
        if got == first:
            break
    assert period == 2**width - 1
    record_checks("lfsr", str(width), period)


@cocotb.test()
async def enable(dut):
    """Holds its state while en is low."""
    start_clock(dut.clk)
    dut.en.value = 0
    await reset(dut.clk, dut.rst_n)
    before = dut.state.value.to_unsigned()
    for _ in range(5):
        await FallingEdge(dut.clk)
        assert dut.state.value.to_unsigned() == before


@pytest.mark.parametrize("width", TAPS)
def test_lfsr(width):
    mask = sum(1 << (tap - 1) for tap in TAPS[width])
    run("bedrock_lfsr", "test_lfsr", {"WIDTH": width, "TAPS": f"{width}'d{mask}"}, tag=f"_{width}")
