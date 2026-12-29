import random

import cocotb
from cocotb.triggers import FallingEdge, ReadOnly

from common.axil import AxilMaster
from common.build import record_checks, run
from common.regmodel import OKAY, SLVERR, RegisterModel
from common.stream import reset, start_clock
from common.wave import Wave

LED, SCRATCH, IRQ = 0x0C, 0x10, 0x08


async def start(dut, stall=0.0):
    start_clock(dut.clk)
    for name in ("status_busy", "irq_done_set", "irq_error_set"):
        getattr(dut, name).value = 0
    bus = AxilMaster(dut, stall)
    await reset(dut.clk, dut.rst_n)
    bus.start()
    await FallingEdge(dut.clk)
    return bus


@cocotb.test()
@cocotb.parametrize(stall=[0.0, 0.5, 0.8])
async def random_access(dut, stall):
    """Random reads and writes, byte strobes and bad addresses, against a model.

    Address and data stall independently, so all three arrival orders happen.
    """
    bus = await start(dut, stall)
    model = RegisterModel()
    for i in range(1500):
        addr = random.choice([0x00, 0x04, 0x08, 0x0C, 0x10, 0x10, 0x14, 0x7C, 0xFC])
        if random.random() < 0.5:
            data, strb = random.getrandbits(32), random.getrandbits(4)
            got, want = await bus.write(addr, data, strb), model.write(addr, data, strb)
        else:
            got, want = await bus.read(addr), model.read(addr)
        assert got == want, f"access {i} to {addr:#04x}: got {got}, expected {want}"
    record_checks("axil_demo", str(stall), 1500)


@cocotb.test()
@cocotb.parametrize(stall=[0.0, 0.5])
async def pipelined(dut, stall):
    """Many writes and reads in flight, answered in order; one per cycle at best."""
    bus = await start(dut, stall)
    count = 400
    values = [random.getrandbits(32) for _ in range(count)]
    bus.aw.send([SCRATCH if i % 8 else 0x14 for i in range(count)])
    bus.w.send([(value, 0xF) for value in values])
    cycles = 0
    while len(bus.b.received) < count:
        await FallingEdge(dut.clk)
        cycles += 1
        assert cycles < 10_000
    assert list(bus.b.received) == [OKAY if i % 8 else SLVERR for i in range(count)]
    if not stall:
        assert cycles <= count + 5, f"{cycles} cycles for {count} writes"
    bus.b.received.clear()
    await bus.write(LED, 0x2A)
    bus.ar.send([LED if i % 3 else SCRATCH for i in range(count)])
    cycles = 0
    while len(bus.r.received) < count:
        await FallingEdge(dut.clk)
        cycles += 1
        assert cycles < 10_000
    assert list(bus.r.received) == [(OKAY, 0x2A if i % 3 else values[-1]) for i in range(count)]
    if not stall:
        assert cycles <= count + 5, f"{cycles} cycles for {count} reads"
    record_checks("axil_demo", f"pipelined_{stall}", 2 * count)


@cocotb.test()
async def data_before_address(dut):
    """W alone gets no response; AW completes it."""
    bus = await start(dut)
    bus.w.send([(0x15, 0xF)])
    for _ in range(10):
        await FallingEdge(dut.clk)
    assert not bus.b.received and dut.led_value.value.to_unsigned() == 0x01
    bus.aw.send([LED])
    for _ in range(5):
        await FallingEdge(dut.clk)
    assert list(bus.b.received) == [OKAY] and dut.led_value.value.to_unsigned() == 0x15


@cocotb.test()
async def interrupt_races(dut):
    """Hardware sets a w1c bit around the moment software clears it.

    An event in the same cycle as the clear, or later, must survive.
    """
    bus = await start(dut)
    same_cycle = 0
    for delay in range(10):
        dut.irq_done_set.value = 0
        assert await bus.write(IRQ, 0b11) == OKAY
        bus.aw.send([IRQ])
        bus.w.send([(0b01, 0xF)])
        cleared = None
        for cycle in range(12):
            dut.irq_done_set.value = int(cycle == delay)
            await ReadOnly()
            if dut.wr_en.value:
                cleared = cycle
            await FallingEdge(dut.clk)
        bus.b.received.clear()
        same_cycle += cleared == delay
        want = int(delay >= cleared)
        assert await bus.read(IRQ) == (OKAY, want), f"event at {delay}, clear at {cleared}"
    assert same_cycle == 1, "the race itself was never exercised"


@cocotb.test()
async def status_is_live(dut):
    bus = await start(dut)
    for busy in (1, 0, 1):
        dut.status_busy.value = busy
        assert await bus.read(0x04) == (OKAY, busy)
        assert await bus.write(0x04, 1 - busy) == SLVERR


@cocotb.test()
async def diagram(dut):
    """W arrives three cycles before AW; the response waits for both."""
    bus = await start(dut)
    s = lambda name: getattr(dut, f"s_axil_{name}")
    wave = Wave(dut.clk, [
        ("awvalid", s("awvalid")), ("awready", s("awready")), ("awaddr", s("awaddr"), s("awvalid")),
        ("wvalid", s("wvalid")), ("wready", s("wready")), ("wdata", s("wdata"), s("wvalid")),
        ("bvalid", s("bvalid")), ("bready", s("bready")), ("led_value", dut.led_value)])
    task = cocotb.start_soon(wave.run())
    bus.w.send([(0x15, 0xF)])
    for _ in range(3):
        await FallingEdge(dut.clk)
    bus.aw.send([LED])
    for _ in range(6):
        await FallingEdge(dut.clk)
    task.cancel()
    wave.save("axil_write")


def test_axil_demo():
    run("bedrock_axil_demo", "test_axil_demo")
