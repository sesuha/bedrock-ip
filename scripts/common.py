"""Shared by mutate.py and synth_table.py."""

import os
import re
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
JOBS = int(os.getenv("JOBS", min(8, os.cpu_count() or 1)))


def library():
    return yaml.safe_load((ROOT / "scripts" / "library.yaml").read_text(encoding="utf-8"))


def markdown_table(header, rows):
    lines = ["| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
    lines += ["| " + " | ".join(str(cell) for cell in row) + " |" for row in rows]
    return "\n".join(lines) + "\n"


def write(path, text):
    path.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {path.relative_to(ROOT)}")


def update_readme(name, text):
    """Replace what is between <!-- name:begin --> and <!-- name:end -->."""
    path = ROOT / "README.md"
    old = path.read_text(encoding="utf-8")
    pattern = rf"(<!-- {name}:begin -->\n).*?(<!-- {name}:end -->)"
    new, count = re.subn(pattern, lambda m: m[1] + text + m[2], old, flags=re.S)
    if count != 1:
        raise SystemExit(f"README.md needs exactly one {name}:begin/{name}:end pair")
    write(path, new)
