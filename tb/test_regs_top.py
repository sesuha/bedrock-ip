import random
import sys

import cocotb
import pytest
from cocotb.triggers import Timer

from common.build import ROOT, record_checks, run
from common.stream import start_clock
from common.uart import UartCable

sys.path.insert(0, str(ROOT / "fpga" / "host"))
import bedrock_host as host  # noqa: E402  the code that talks to the real board
import demo_regs as reg  # noqa: E402

CLKS_PER_BIT = 16
TIMEOUT_CLKS = 2000


class Port:
    """bedrock_host.RegisterPort, with a simulated cable instead of pyserial."""

    def __init__(self, cable):
        self.cable = cable

    async def write(self, addr, data):
        await self.cable.write(host.encode_write(addr, data))
        host.decode_write(await self.cable.read(host.WRITE_REPLY), addr)

    async def read(self, addr):
        await self.cable.write(host.encode_read(addr))
        return host.decode_read(await self.cable.read(host.READ_REPLY), addr)


async def start(dut):
    start_clock(dut.clk, 10)
    dut.button.value = 0
    cable = UartCable(dut.uart_rx, dut.uart_tx, CLKS_PER_BIT * 10)
    await Timer(1, unit="us")
    return cable, Port(cable)


@cocotb.test()
async def registers_from_python(dut):
    """Write and read back through every layer, from UART pin to register."""
    _, regs = await start(dut)
    for _ in range(100):
        value = random.getrandbits(32)
        await regs.write(reg.DEMO_SCRATCH_OFFSET, value)
        assert await regs.read(reg.DEMO_SCRATCH_OFFSET) == value
    for value in (0x01, 0x2A, 0x3F):
        await regs.write(reg.DEMO_LED_OFFSET, value)
        assert dut.led.value.to_unsigned() == ~value & 0x3F  # active-low
    record_checks("regs_top", "registers", 203)


@cocotb.test()
async def errors_are_reported(dut):
    """A refused access raises BusError and leaves the link in step."""
    _, regs = await start(dut)
    await regs.write(reg.DEMO_LED_OFFSET, 0x15)
    for access in (regs.read(0xFC), regs.write(0xFC, 1), regs.write(reg.DEMO_STATUS_OFFSET, 1)):
        with pytest.raises(host.BusError, match="SLVERR"):
            await access
    assert await regs.read(reg.DEMO_LED_OFFSET) == 0x15


@cocotb.test()
async def recovers_from_lost_bytes(dut):
    """Cut a command short at every point; after the timeout all is well again."""
    cable, regs = await start(dut)
    command = host.encode_write(reg.DEMO_SCRATCH_OFFSET, 0x57525752)  # data that looks like commands
    for length in range(1, len(command)):
        await cable.write(command[:length])
        await Timer((TIMEOUT_CLKS + 200) * 10, unit="ns")
        assert not cable.received
        await regs.write(reg.DEMO_SCRATCH_OFFSET, length)
        assert await regs.read(reg.DEMO_SCRATCH_OFFSET) == length


@cocotb.test()
async def button_and_bad_byte(dut):
    """A press shows in STATUS and IRQ.done; a framing error in IRQ.error."""
    cable, regs = await start(dut)
    assert await regs.read(reg.DEMO_IRQ_OFFSET) == 0
    dut.button.value = 1
    assert await regs.read(reg.DEMO_STATUS_OFFSET) == 1
    assert await regs.read(reg.DEMO_IRQ_OFFSET) == reg.DEMO_IRQ_DONE_MASK
    await regs.write(reg.DEMO_IRQ_OFFSET, reg.DEMO_IRQ_DONE_MASK)
    assert await regs.read(reg.DEMO_IRQ_OFFSET) == 0  # held down isn't pressed again
    dut.uart_rx.value = 0  # a break: far longer than one frame
    await Timer(CLKS_PER_BIT * 10 * 15, unit="ns")
    dut.uart_rx.value = 1
    await Timer(CLKS_PER_BIT * 10 * 2, unit="ns")
    assert await regs.read(reg.DEMO_IRQ_OFFSET) == reg.DEMO_IRQ_ERROR_MASK


def test_regs_top():
    run("regs_top", "test_regs_top", {"CLKS_PER_BIT": CLKS_PER_BIT, "TIMEOUT_CLKS": TIMEOUT_CLKS},
        sources=[ROOT / "fpga" / "regs_top.sv"])
