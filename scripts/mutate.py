#!/usr/bin/env python3
"""Plant each known bug and record which check notices it.

Bugs sit in the RTL behind `ifdef BUG_<name>` and are listed in library.yaml.
For every bug this rebuilds the block with the macro defined, then runs its
simulation, its proofs and, if it promises registered outputs, the check for
combinational paths. It first checks that everything passes without a bug,
because a test that always fails would "catch" anything.

Usage: mutate.py [block ...]     (all blocks and docs/bug-injection.md if none)
"""

import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from comb_paths import comb_paths, target
from common import JOBS, ROOT, library, markdown_table, update_section, write


def run_sim(test, bug, work):
    """Returns None if the test passed, else the names of the failing tests."""
    env = dict(os.environ, BEDROCK_BUILD=str(work), COCOTB_RANDOM_SEED="1")
    if bug:
        env["BEDROCK_DEFINES"] = f"BUG_{bug}"
    result = subprocess.run(
        [sys.executable, "-m", "pytest", "-q", "-p", "no:cacheprovider", f"tb/test_{test}.py"],
        cwd=ROOT, env=env, capture_output=True, text=True, timeout=900)
    if result.returncode == 0:
        return None
    if re.search(r"^BEDROCK_BUILD_ERROR$", result.stdout, re.M):
        raise SystemExit(f"{bug}: {test} doesn't build\n{result.stdout[-3000:]}")
    failed = re.findall(r"\*\* test_\w+\.(\w+)\S*\s+FAIL", result.stdout)
    if not failed:
        raise SystemExit(f"{bug}: {test} failed without a failing test\n{result.stdout[-3000:]}")
    return list(dict.fromkeys(failed))


def run_formal(name, bug, work):
    """Returns (status, detail); status is PASS, FAIL or UNKNOWN."""
    text = (ROOT / "formal" / f"{name}.sby").read_text(encoding="utf-8")
    task = "prove" if re.search(r"^prove$", text, re.M) else "bmc"
    if bug:
        text = text.replace("[script]\n", f"[script]\nread -define BUG_{bug}\n")
    text = re.sub(r"^(\.\./\S+|\w[\w/]*\.sv)$",
                  lambda m: str((ROOT / "formal" / m[1]).resolve()), text, flags=re.M)
    sby = work / f"{name}.sby"
    sby.write_text(text)
    out = work / f"{name}_{task}"
    subprocess.run(["sby", "-f", "-d", str(out), str(sby), task], capture_output=True, timeout=900)
    status = (out / "status").read_text().split()[0]
    log = (out / "logfile.txt").read_text()
    if status == "FAIL":
        hit = re.search(r"failed assertion (\S+) at .*? step (\d+)", log)
        return status, (f"`{hit[1].split('.')[-1]}`, step {hit[2]}" if hit else "")
    if status not in ("PASS", "UNKNOWN"):
        raise SystemExit(f"{bug}: {name} ended with {status}\n{log[-3000:]}")
    return status, ""


def job(args):
    kind, name, bug = args
    if kind == "paths":
        return args, comb_paths(name, bug)
    with tempfile.TemporaryDirectory(prefix="mutate_") as work:
        return args, (run_sim if kind == "sim" else run_formal)(name, bug, Path(work))


def main():
    lib = library()
    blocks = sys.argv[1:] or list(lib)
    jobs = []
    for block in blocks:
        entry = lib[block]
        rtl = "".join(p.read_text(encoding="utf-8") for p in (ROOT / "rtl").glob("*.sv"))
        for bug in entry.get("bugs", {}):
            if not re.search(rf"`(ifdef|ifndef|elsif) BUG_{bug}\n", rtl):
                raise SystemExit(f"BUG_{bug} is listed for {block} but isn't in the RTL")
        for bug in [None, *entry.get("bugs", {})]:
            jobs += [("sim", t, bug) for t in entry["tests"]]
            jobs += [("formal", f, bug) for f in entry["formal"]]
            jobs += [("paths", target(entry), bug)] if target(entry) else []
    with ThreadPoolExecutor(JOBS) as pool:
        results = dict(pool.map(job, dict.fromkeys(jobs)))

    for (kind, name, bug), result in results.items():
        passed = {"sim": result is None, "formal": result and result[0] == "PASS", "paths": result == []}[kind]
        if bug is None and not passed:
            raise SystemExit(f"baseline {kind} {name} doesn't pass, so the table would mean nothing")

    rows, escapes, caught = [], [], 0
    for block in blocks:
        entry = lib[block]
        for bug, what in entry.get("bugs", {}).items():
            sims = [t for name in entry["tests"] for t in results["sim", name, bug] or []]
            proofs = [results["formal", name, bug] for name in entry["formal"]]
            failed = [detail for status, detail in proofs if status == "FAIL"]
            unknown = any(status == "UNKNOWN" for status, _ in proofs)
            paths = results.get(("paths", target(entry), bug))
            structure = "n/a" if paths is None else f"`{paths[0]}`" if paths else "missed"
            sim = "`" + sims[0] + "`" if sims else "missed"
            formal = failed[0] if failed else "proof no longer closes" if unknown else "missed"
            rows.append([f"`{entry['module']}`", what, sim, formal, structure])
            print(f"{block:18} {bug:24} sim: {sim:28} formal: {formal:28} structure: {structure}")
            if sims or failed or unknown or paths:
                caught += 1
                if bug in entry.get("escapes", {}):
                    raise SystemExit(f"{bug} is listed as an escape but was caught")
            else:
                why = entry.get("escapes", {}).get(bug)
                if not why:
                    raise SystemExit(f"{bug} got past everything: explain it under `escapes`")
                escapes.append(f"- **{what}** (`{entry['module']}`). {why}")
    if sys.argv[1:]:
        return

    table = markdown_table(["Block", "Planted bug", "Simulation", "Formal", "Structure"], rows)
    summary = f"{caught} of {len(rows)} planted bugs are caught by at least one check.\n"
    escaped = "\n".join(escapes) + "\n" if escapes else "None.\n"
    write(ROOT / "docs" / "bug-injection.md", f"""# Bug injection

Generated by `make bugs`; don't edit by hand.

Each bug sits in the RTL behind `` `ifdef BUG_<name> ``. `scripts/mutate.py`
switches them on one at a time and runs the block's normal tests and proofs. The
simulation column names the first test that failed. The formal column names the
assertion and the step at which it failed. The structure column is the search for
combinational paths from input to output, run only on blocks that promise to have
none ("n/a" elsewhere). "Missed" means the check passed with the bug in place.

{summary}
{table}
## Bugs that got past everything

{escaped}""")
    update_section(ROOT / "README.md", "bugs", summary + "\n" + table)


if __name__ == "__main__":
    main()
