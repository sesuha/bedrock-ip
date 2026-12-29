import random

import cocotb
from cocotb.triggers import FallingEdge, ReadOnly

from common.build import record_checks, run
from common.stream import reset, start_clock
from common.wave import Wave

N = 4


async def start(dut):
    start_clock(dut.clk)
    dut.req.value = 0
    dut.ack.value = 0
    await reset(dut.clk, dut.rst_n)


@cocotb.test()
async def random_requests(dut):
    """Legal grants, and nobody waits for more than N-1 others."""
    await start(dut)
    waiting = [None] * N  # grants to others since each requester started asking
    grants = 0
    for _ in range(20_000):
        for i in range(N):
            if waiting[i] is None and random.random() < 0.3:
                waiting[i] = 0
        req = sum(1 << i for i in range(N) if waiting[i] is not None)
        ack = random.random() < 0.7
        dut.req.value = req
        dut.ack.value = int(ack)
        await ReadOnly()
        gnt = dut.gnt.value.to_unsigned()
        assert gnt & ~req == 0, f"granted {gnt:04b}, asked {req:04b}"
        assert gnt.bit_count() == (1 if req else 0)
        if gnt and ack:
            grants += 1
            for i in range(N):
                if gnt >> i & 1:
                    waiting[i] = None
                elif waiting[i] is not None:
                    waiting[i] += 1
                    assert waiting[i] <= N - 1, f"requester {i} passed over {waiting[i]} times"
        await FallingEdge(dut.clk)
    record_checks("rr_arbiter", "random", grants)


@cocotb.test()
async def everyone_asks(dut):
    """Under full load the grant simply rotates."""
    await start(dut)
    dut.req.value = (1 << N) - 1
    dut.ack.value = 1
    for i in range(5 * N):
        await ReadOnly()
        assert dut.gnt.value.to_unsigned() == 1 << (i % N)
        await FallingEdge(dut.clk)


@cocotb.test()
async def diagram(dut):
    """Requesters 0, 1 and 3 ask; ack is low for one cycle."""
    await start(dut)
    wave = Wave(dut.clk, [("req", dut.req), ("ack", dut.ack), ("gnt", dut.gnt), ("mask", dut.mask)])
    task = cocotb.start_soon(wave.run())
    for req, ack in [(0xB, 1), (0xB, 0), (0xB, 1), (0xB, 1), (0xB, 1), (0x8, 1), (0, 1)]:
        dut.req.value, dut.ack.value = req, ack
        await FallingEdge(dut.clk)
    task.cancel()
    wave.save("rr_arbiter")


def test_rr_arbiter():
    run("bedrock_rr_arbiter", "test_rr_arbiter", {"N": N})
