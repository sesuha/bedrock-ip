import random

import cocotb
from cocotb.triggers import Timer

from common.build import ROOT, record_checks, run
from common.stream import start_clock
from common.uart import UartCable

CLKS_PER_BIT = 16


@cocotb.test()
async def echo(dut):
    """The same test as fpga/host/echo_test.py: random bytes come back unchanged."""
    start_clock(dut.clk, 10)
    cable = UartCable(dut.uart_rx, dut.uart_tx, CLKS_PER_BIT * 10)
    await Timer(1, unit="us")
    data = random.randbytes(1000)
    sender = cocotb.start_soon(cable.write(data))
    got = await cable.read(len(data))
    await sender
    assert got == data
    record_checks("echo_top", "echo", len(data))


def test_echo_top():
    run("echo_top", "test_echo_top", {"CLKS_PER_BIT": CLKS_PER_BIT}, sources=[ROOT / "fpga" / "echo_top.sv"])
