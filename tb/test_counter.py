import os
import random
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge
from cocotb_tools.runner import get_runner

MAX = 9


@cocotb.test()
async def random_enable(dut):
    """Compare the DUT with a Python model for 1000 random cycles."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.en.value = 0
    for _ in range(2):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1

    model = 0
    for cycle in range(1000):
        en = random.getrandbits(1)
        dut.en.value = en                 # drive on the falling edge
        await RisingEdge(dut.clk)
        if en:
            model = 0 if model == MAX else model + 1
        await FallingEdge(dut.clk)        # sample once outputs have settled
        got = dut.count.value.to_unsigned()
        assert got == model, f"cycle {cycle}: got {got}, expected {model}"


def test_counter():
    root = Path(__file__).resolve().parent.parent
    sim = os.getenv("SIM", "verilator")
    runner = get_runner(sim)
    runner.build(
        sources=[root / "rtl" / "bedrock_counter.sv"],
        hdl_toplevel="bedrock_counter",
        parameters={"WIDTH": 4, "MAX": MAX},
        timescale=("1ns", "1ps"),         # Icarus fails without this
        build_dir=root / "build" / f"counter_{sim}",
        always=True,
    )
    runner.test(hdl_toplevel="bedrock_counter", test_module="test_counter")
