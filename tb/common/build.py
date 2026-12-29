"""Build one block with the simulator and run its cocotb tests."""

import json
import os
from pathlib import Path

from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parent.parent.parent


def run(toplevel, test_module, parameters=None, tag="", sources=None):
    """Simulate rtl/<toplevel>.sv against tb/<test_module>.py.

    Submodules are found in rtl/ by file name, so only the top is listed.
    Environment variables:
      SIM              simulator, default verilator
      WAVES=1          record dump.vcd in the build directory
      BEDROCK_DEFINES  comma-separated macros, e.g. BUG_FIFO_FULL_LATE
      BEDROCK_BUILD    build directory, default build/
    """
    sim = os.getenv("SIM", "verilator")
    defines = {name: 1 for name in os.getenv("BEDROCK_DEFINES", "").split(",") if name}
    build_dir = ROOT / os.getenv("BEDROCK_BUILD", "build") / f"{toplevel}{tag}_{sim}"
    runner = get_runner(sim)
    try:
        runner.build(
            sources=sources or [ROOT / "rtl" / f"{toplevel}.sv"],
            hdl_toplevel=toplevel,
            parameters=parameters or {},
            defines=defines,
            build_args=["-y", str(ROOT / "rtl")],
            timescale=("1ns", "1ps"),
            build_dir=build_dir,
            always=True,
        )
    except BaseException:
        print("BEDROCK_BUILD_ERROR")  # lets mutate.py tell a broken build from a caught bug
        raise
    runner.test(hdl_toplevel=toplevel, test_module=test_module, build_dir=build_dir)


def record_checks(block, name, count):
    """Save how many items a test compared; synth_table.py reports the total."""
    out = ROOT / os.getenv("BEDROCK_BUILD", "build") / "stats" / block
    out.mkdir(parents=True, exist_ok=True)
    (out / f"{name}.json").write_text(json.dumps({"checks": count}))
