"""Drivers and checkers for valid/ready streams.

All signals are driven on the falling edge. Whether a transfer will happen on
the next rising edge is decided in the ReadOnly phase straight after, when
everything combinational has settled, so there is no race with the clock.
"""

import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge


def start_clock(clk, period_ns=10):
    Clock(clk, period_ns, unit="ns").start()


async def reset(clk, rst_n, cycles=2):
    """Hold an active-low reset, then release it on a falling edge."""
    rst_n.value = 0
    for _ in range(cycles):
        await RisingEdge(clk)
    await FallingEdge(clk)
    rst_n.value = 1


def _drive(handle, item):
    """One signal, or a list of signals that travel together."""
    if isinstance(handle, (list, tuple)):
        for h, value in zip(handle, item, strict=True):
            h.value = value
    else:
        handle.value = item


def _sample(handle):
    if isinstance(handle, (list, tuple)):
        return tuple(h.value.to_unsigned() for h in handle)
    return handle.value.to_unsigned()


class ValidReadySource:
    """Sends queued items. Never waits for ready before raising valid."""

    def __init__(self, clk, valid, ready, data, stall=0.0):
        self.clk, self.valid, self.ready, self.data = clk, valid, ready, data
        self.stall = stall  # chance of idling for a cycle before each item
        self.queue = deque()
        valid.value = 0
        _drive(data, [0] * len(data) if isinstance(data, (list, tuple)) else 0)

    def send(self, items):
        self.queue.extend(items)

    async def run(self):
        await FallingEdge(self.clk)
        while True:
            if not self.queue or random.random() < self.stall:
                self.valid.value = 0
                await FallingEdge(self.clk)
                continue
            self.valid.value = 1
            _drive(self.data, self.queue[0])
            while True:
                await ReadOnly()
                accepted = bool(self.ready.value)
                await FallingEdge(self.clk)
                if accepted:
                    break
            self.queue.popleft()


class ValidReadySink:
    """Accepts items and checks that a stalled offer never changes."""

    def __init__(self, clk, valid, ready, data, stall=0.0):
        self.clk, self.valid, self.ready, self.data = clk, valid, ready, data
        self.stall = stall  # chance of refusing in any given cycle
        self.received = deque()
        self.gaps = 0  # cycles in which we were ready but nothing was offered
        ready.value = 0

    async def run(self):
        await FallingEdge(self.clk)
        stalled = None
        while True:
            ready = random.random() >= self.stall
            self.ready.value = int(ready)
            await ReadOnly()
            valid = bool(self.valid.value)
            data = _sample(self.data) if valid else None
            if stalled is not None:
                assert valid, "valid dropped before the transfer"
                assert data == stalled, f"data changed while stalled: {stalled} -> {data}"
            if valid and ready:
                self.received.append(data)
            elif ready:
                self.gaps += 1
            stalled = data if valid and not ready else None
            await FallingEdge(self.clk)


class Scoreboard:
    """Compares what came out with what should have, in order."""

    def __init__(self, expected):
        self.expected = deque(expected)
        self.total = len(self.expected)
        self.checked = 0

    def check(self, received):
        while received:
            got = received.popleft()
            assert self.expected, f"extra item {got} after all {self.total} expected"
            want = self.expected.popleft()
            assert got == want, f"item {self.checked}: got {got}, expected {want}"
            self.checked += 1

    async def drain(self, clk, sink, timeout_cycles):
        """Wait for every expected item, then make sure nothing extra follows.

        Returns how many cycles the sink had to wait for data on the way.
        """
        for _ in range(timeout_cycles):
            await FallingEdge(clk)
            self.check(sink.received)
            if not self.expected:
                break
        assert not self.expected, f"timed out with {len(self.expected)} of {self.total} items missing"
        gaps = sink.gaps
        for _ in range(50):
            await FallingEdge(clk)
        self.check(sink.received)
        return gaps


async def cross_and_check(dut, items, src, dst, stall_in=0.0, stall_out=0.0):
    """Push items from one clock domain to another.

    src and dst are (clock name, reset name, period in ns).
    """
    items = list(items)
    (sclk, srst, sns), (dclk, drst, dns) = src, dst
    sclk, srst, dclk, drst = (getattr(dut, name) for name in (sclk, srst, dclk, drst))
    start_clock(sclk, sns)
    start_clock(dclk, dns)
    source = ValidReadySource(sclk, dut.s_valid, dut.s_ready, dut.s_data, stall_in)
    sink = ValidReadySink(dclk, dut.m_valid, dut.m_ready, dut.m_data, stall_out)
    other = cocotb.start_soon(reset(dclk, drst))
    await reset(sclk, srst)
    await other
    source.send(items)
    cocotb.start_soon(source.run())
    cocotb.start_soon(sink.run())
    board = Scoreboard(items)
    slowest = max(1.0, sns / dns)
    await board.drain(dclk, sink, int(1000 + len(items) * 30 * slowest))
    return board


async def send_and_check(dut, items, stall_in=0.0, stall_out=0.0):
    """Push items through a single-clock block with s_* and m_* streams.

    Returns the scoreboard and the number of cycles the sink went hungry.
    """
    items = list(items)
    start_clock(dut.clk)
    source = ValidReadySource(dut.clk, dut.s_valid, dut.s_ready, dut.s_data, stall_in)
    sink = ValidReadySink(dut.clk, dut.m_valid, dut.m_ready, dut.m_data, stall_out)
    await reset(dut.clk, dut.rst_n)
    source.send(items)
    cocotb.start_soon(source.run())
    cocotb.start_soon(sink.run())
    board = Scoreboard(items)
    gaps = await board.drain(dut.clk, sink, 1000 + len(items) * 15)
    return board, gaps
