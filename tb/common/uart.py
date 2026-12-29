"""The far end of a UART cable: sends and receives bytes on two pins."""

from collections import deque

import cocotb
from cocotb.triggers import Event, FallingEdge, Timer, with_timeout


class UartCable:
    def __init__(self, to_dut, from_dut, bit_ns):
        self.to_dut, self.from_dut, self.bit_ns = to_dut, from_dut, bit_ns
        self.received = deque()
        self.arrived = Event()
        to_dut.value = 1
        cocotb.start_soon(self._receive())

    async def write(self, data):
        for byte in data:
            for bit in [0, *(byte >> i & 1 for i in range(8)), 1]:
                self.to_dut.value = bit
                await Timer(self.bit_ns, unit="ns")

    async def _receive(self):
        while True:
            await FallingEdge(self.from_dut)
            await Timer(self.bit_ns // 2, unit="ns")
            byte = 0
            for i in range(8):
                await Timer(self.bit_ns, unit="ns")
                byte |= int(self.from_dut.value) << i
            await Timer(self.bit_ns, unit="ns")
            assert self.from_dut.value == 1, "no stop bit"
            self.received.append(byte)
            self.arrived.set()

    async def read(self, count, timeout_bits=200):
        """Like pyserial: returns fewer bytes if they don't arrive in time."""
        got = bytearray()
        while len(got) < count:
            if self.received:
                got.append(self.received.popleft())
                continue
            self.arrived.clear()
            try:
                await with_timeout(self.arrived.wait(), timeout_bits * self.bit_ns, "ns")
            except cocotb.triggers.SimTimeoutError:
                break
        return bytes(got)
