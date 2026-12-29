import random

import cocotb
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from common.build import record_checks, run
from common.stream import reset, start_clock
from common.wave import Wave


async def start(dut, src_ns, dst_ns):
    start_clock(dut.src_clk, src_ns)
    start_clock(dut.dst_clk, dst_ns)
    dut.src_pulse.value = 0
    dst = cocotb.start_soon(reset(dut.dst_clk, dut.dst_rst_n))
    await reset(dut.src_clk, dut.src_rst_n)
    await dst
    seen = []

    async def count():
        while True:
            await FallingEdge(dut.dst_clk)
            if dut.dst_pulse.value:
                seen.append(1)

    cocotb.start_soon(count())
    await FallingEdge(dut.src_clk)
    return seen


async def send(dut, pulses, spacing):
    """One-cycle pulses whose rising edges are `spacing` src cycles apart."""
    for _ in range(pulses):
        dut.src_pulse.value = 1
        await FallingEdge(dut.src_clk)
        if spacing > 1:
            dut.src_pulse.value = 0
        for _ in range(spacing - 1):
            await FallingEdge(dut.src_clk)
    dut.src_pulse.value = 0


@cocotb.test()
@cocotb.parametrize(src_ns=[10.0, 3.0, 97.0], dst_ns=[13.7, 3.1, 101.0])
async def legal_spacing(dut, src_ns, dst_ns):
    """N pulses in, exactly N out, as long as they are over one dst period apart."""
    seen = await start(dut, src_ns, dst_ns)
    sent = 0
    for _ in range(200):
        closest = int(dst_ns / src_ns) + 1
        await send(dut, 1, closest + random.randrange(3))
        sent += 1
    await Timer(int(6 * (src_ns + dst_ns)), unit="ns")
    assert len(seen) == sent, f"sent {sent}, received {len(seen)}"
    record_checks("pulse_sync", f"{src_ns}_{dst_ns}", sent)


@cocotb.test()
async def too_close(dut):
    """Two pulses inside one dst period cancel out: this is the documented limit."""
    seen = await start(dut, 3.0, 101.0)
    await RisingEdge(dut.dst_clk)
    await FallingEdge(dut.src_clk)
    await send(dut, 2, 2)
    await Timer(1, unit="us")
    assert len(seen) == 0, "expected both pulses to vanish"


@cocotb.test()
async def diagram(dut):
    """One pulse from a 10 ns clock to a 10 ns clock, for the documentation."""
    await start(dut, 10.0, 10.0)
    wave = Wave(dut.src_clk, [("src_pulse", dut.src_pulse), ("toggle", dut.toggle),
                              ("synced", dut.synced), ("last", dut.last), ("dst_pulse", dut.dst_pulse)])
    task = cocotb.start_soon(wave.run())
    for pulse in (0, 1, 0, 0, 0, 0):
        dut.src_pulse.value = pulse
        await FallingEdge(dut.src_clk)
    task.cancel()
    wave.save("pulse_sync")


def test_pulse_sync():
    run("bedrock_pulse_sync", "test_pulse_sync")
