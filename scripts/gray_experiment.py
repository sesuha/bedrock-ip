#!/usr/bin/env python3
"""Run the Gray-code experiment and put the results in docs/gray-experiment.md."""

import re
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from common import JOBS, ROOT, markdown_table, update_section

SOURCE = ROOT / "formal" / "gray_experiment" / "gray_experiment.sv"
DEPTH = 20
CHECKS = {
    "FLAGS": "No overflow or underflow",
    "LEVEL": "Computed fill levels are safe",
    "ONE_BIT": "Pointer changes one bit at a time",
}


def bmc(case):
    gray, skew, check = case
    with tempfile.TemporaryDirectory() as tmp:
        sby = Path(tmp) / "run.sby"
        sby.write_text(f"""[options]
mode bmc
depth {DEPTH}
[engines]
smtbmc z3
[script]
read -define CHECK_{check}
read -formal gray_experiment.sv
chparam -set GRAY 1'b{gray} -set SKEW 1'b{skew} gray_experiment
prep -top gray_experiment
[files]
{SOURCE}
""")
        subprocess.run(["sby", "-f", "-d", f"{tmp}/out", str(sby)], capture_output=True, timeout=600)
        log = Path(tmp, "out", "logfile.txt").read_text()
        status = Path(tmp, "out", "status").read_text().split()[0]
    if status == "PASS":
        return f"passes to depth {DEPTH}"
    hit = re.search(r"failed assertion (\S+) at .*? step (\d+)", log)
    if status != "FAIL" or not hit:
        raise SystemExit(f"{case}: {status}\n{log[-2000:]}")
    return f"**fails at step {hit[2]}** (`{hit[1].split('.')[-1]}`)"


def main():
    cases = [(gray, skew, check) for check in CHECKS for skew in (0, 1) for gray in (0, 1)]
    with ThreadPoolExecutor(JOBS) as pool:
        results = dict(zip(cases, pool.map(bmc, cases)))
    rows = [[what, "each bit old or new" if skew else "none", results[0, skew, check], results[1, skew, check]]
            for check, what in CHECKS.items() for skew in (0, 1)]
    table = markdown_table(["Check", "Skew", "Binary pointers", "Gray pointers"], rows)
    print(table)
    update_section(ROOT / "docs" / "gray-experiment.md", "experiment", table)


if __name__ == "__main__":
    main()
