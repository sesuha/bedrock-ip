import random

import cocotb

from common.build import record_checks, run
from common.stream import cross_and_check

WIDTH = 8
TRANSFERS = 500


@cocotb.test()
@cocotb.parametrize(src_ns=[10.0, 3.0, 97.0], dst_ns=[13.7, 3.1, 101.0], stall=[0.0, 0.5])
async def random_values(dut, src_ns, dst_ns, stall):
    """Every value arrives once, in order, whatever the clock ratio."""
    items = [random.getrandbits(WIDTH) for _ in range(TRANSFERS)]
    board = await cross_and_check(dut, items, ("src_clk", "src_rst_n", src_ns),
                                  ("dst_clk", "dst_rst_n", dst_ns), stall, stall)
    record_checks("handshake_sync", f"{src_ns}_{dst_ns}_{stall}", board.checked)


def test_handshake_sync():
    run("bedrock_handshake_sync", "test_handshake_sync", {"WIDTH": WIDTH})
