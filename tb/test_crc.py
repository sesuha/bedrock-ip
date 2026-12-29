import binascii
import random
import zlib

import cocotb
import pytest
from cocotb.triggers import FallingEdge

from common.build import record_checks, run
from common.stream import reset, start_clock
from common.wave import Wave

# The references are Python's own C implementations, not a second CRC written
# for this test: that one could share a misunderstanding with the RTL.
REFERENCE = {32: zlib.crc32, 16: lambda data: binascii.crc_hqx(data, 0xFFFF)}
CHECK = {32: 0xCBF43926, 16: 0x29B1}  # published results for b"123456789"

CRC16 = {"WIDTH": 16, "POLY": "16'h1021", "INIT": "16'hFFFF", "REFLECT": "1'b0", "XOR_OUT": "16'h0000"}


async def crc_of(dut, message, gaps=False):
    """Feed one message, a byte or a bit at a time depending on the block."""
    width = len(dut.crc)
    dut.clear.value = 1
    await FallingEdge(dut.clk)
    dut.clear.value = 0
    for byte in message:
        if len(dut.data) == 8:
            units = [byte]
        elif width == 32:
            units = [byte >> i & 1 for i in range(8)]
        else:
            units = [byte >> i & 1 for i in reversed(range(8))]
        for unit in units:
            while gaps and random.random() < 0.3:
                dut.en.value = 0
                dut.data.value = random.getrandbits(len(dut.data))
                await FallingEdge(dut.clk)
            dut.en.value = 1
            dut.data.value = unit
            await FallingEdge(dut.clk)
    dut.en.value = 0
    return dut.crc.value.to_unsigned()


async def start(dut):
    start_clock(dut.clk)
    dut.clear.value = 0
    dut.en.value = 0
    await reset(dut.clk, dut.rst_n)


@cocotb.test()
async def published_check_value(dut):
    await start(dut)
    got = await crc_of(dut, b"123456789")
    assert got == CHECK[len(dut.crc)], f"got {got:#x}"


@cocotb.test()
async def random_messages(dut):
    await start(dut)
    width = len(dut.crc)
    total = 0
    for n in range(300):
        message = random.randbytes(random.randrange(0, 65))
        got = await crc_of(dut, message, gaps=n % 2 == 1)
        want = REFERENCE[width](message)
        assert got == want, f"{message.hex()}: got {got:#x}, expected {want:#x}"
        total += 1
    record_checks("crc", f"{len(dut.data)}_{width}", total)


@cocotb.test()
async def diagram(dut):
    """The first bytes of 123456789."""
    await start(dut)
    wave = Wave(dut.clk, [("clear", dut.clear), ("en", dut.en), ("data", dut.data, dut.en), ("crc", dut.crc)])
    task = cocotb.start_soon(wave.run())
    await crc_of(dut, b"1234")
    await FallingEdge(dut.clk)
    task.cancel()
    if len(dut.data) == 8 and len(dut.crc) == 32:
        wave.save("crc")


@pytest.mark.parametrize("block", ["bedrock_crc", "bedrock_crc_serial"])
@pytest.mark.parametrize("width", [32, 16])
def test_crc(block, width):
    run(block, "test_crc", CRC16 if width == 16 else {}, tag=f"_{width}")
