import random

import cocotb
from cocotb.triggers import FallingEdge, ReadOnly

from common.build import record_checks, run
from common.regmodel import OKAY, SLVERR, RegisterModel
from common.stream import reset, start_clock
from common.wave import Wave


async def start(dut):
    start_clock(dut.clk)
    for name in ("psel", "penable", "pwrite", "paddr", "pwdata", "pstrb", "status_busy", "irq_done_set", "irq_error_set"):
        getattr(dut, name).value = 0
    await reset(dut.clk, dut.rst_n)


async def transfer(dut, addr, data=None, strb=0xF):
    """One APB transfer. Returns the response for a write, (response, data) for a read."""
    dut.psel.value, dut.penable.value = 1, 0
    dut.pwrite.value = int(data is not None)
    dut.paddr.value = addr
    dut.pwdata.value = data or 0
    dut.pstrb.value = strb if data is not None else 0
    await FallingEdge(dut.clk)
    dut.penable.value = 1
    await ReadOnly()
    while not dut.pready.value:
        await FallingEdge(dut.clk)
        await ReadOnly()
    response = SLVERR if dut.pslverr.value else OKAY
    result = response if data is not None else (response, dut.prdata.value.to_unsigned())
    await FallingEdge(dut.clk)
    dut.psel.value, dut.penable.value = 0, 0
    return result


@cocotb.test()
async def random_access(dut):
    """Random reads and writes, back to back or with gaps, against a model."""
    await start(dut)
    model = RegisterModel()
    for i in range(5000):
        addr = random.choice([0x00, 0x04, 0x08, 0x0C, 0x10, 0x10, 0x14, 0x7C, 0xFC])
        if random.random() < 0.5:
            data, strb = random.getrandbits(32), random.getrandbits(4)
            got, want = await transfer(dut, addr, data, strb), model.write(addr, data, strb)
        else:
            got, want = await transfer(dut, addr), model.read(addr)
        assert got == want, f"access {i} to {addr:#04x}: got {got}, expected {want}"
        while random.random() < 0.3:
            await FallingEdge(dut.clk)
    record_checks("apb_demo", "random", 5000)


@cocotb.test()
async def write_strobes_once(dut):
    """The core sees exactly one write per transfer."""
    await start(dut)
    writes = 0

    async def count():
        nonlocal writes
        while True:
            await ReadOnly()
            writes += int(dut.wr_en.value)
            await FallingEdge(dut.clk)

    task = cocotb.start_soon(count())
    for i in range(20):
        await transfer(dut, 0x10, i)
    task.cancel()
    assert writes == 20, f"{writes} write strobes for 20 transfers"


@cocotb.test()
async def diagram(dut):
    """A write to LED, then a read of it."""
    await start(dut)
    wave = Wave(dut.clk, [
        ("psel", dut.psel), ("penable", dut.penable), ("pwrite", dut.pwrite), ("paddr", dut.paddr, dut.psel),
        ("pwdata", dut.pwdata, dut.pwrite), ("prdata", dut.prdata, dut.penable), ("led_value", dut.led_value)])
    task = cocotb.start_soon(wave.run())
    await FallingEdge(dut.clk)
    await transfer(dut, 0x0C, 0x15)
    await transfer(dut, 0x0C)
    await FallingEdge(dut.clk)
    task.cancel()
    wave.save("apb")


def test_apb_demo():
    run("bedrock_apb_demo", "test_apb_demo")
