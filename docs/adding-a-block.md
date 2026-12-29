# Adding a block

The Makefile finds files by name, so a block joins `make` and CI by existing.
Take `foo` as an example.

| File | What it is |
|---|---|
| `rtl/bedrock_foo.sv` | The module, with its assertions at the bottom |
| `tb/test_foo.py` | cocotb tests and one pytest function that builds and runs them |
| `formal/foo.sby` | Proof recipe, with a `prove` or `bmc` task and a `cover` task |
| `scripts/library.yaml` | An entry, for the tables and the block's page |

## 1. RTL

- Start with a comment that says what the block does and the idea that makes it
  work. `make docs` puts it at the top of the block's page.
- Streams are `s_valid`/`s_ready`/`s_data` in and `m_*` out. `valid` never waits
  for `ready`, and holds until the transfer.
- Use a synchronous active-low `rst_n`. A block with two clocks gets one reset per
  clock, asserted asynchronously and released synchronously.
- Reset control state only. Data registers don't need it.

## 2. Simulation

Copy `tb/test_skid_buffer.py` for a stream block or `tb/test_lfsr.py` for anything
else. `tb/common/` has what the tests share:

| Module | Provides |
|---|---|
| `build.py` | `run()` builds and simulates, `record_checks()` feeds the results table |
| `stream.py` | Clock, reset, stream source and sink with random stalls, scoreboard |
| `axil.py`, `uart.py` | An AXI4-Lite master and the far end of a serial cable |
| `regmodel.py` | A register model built from the same YAML as the RTL |
| `wave.py` | Captures a timing diagram for the docs |

Compare with something independent, such as a Python model or library. Drive
inputs on the falling edge and look at outputs in `ReadOnly()`, when everything
has settled.

## 3. Proof

```systemverilog
`ifdef FORMAL
    // Assertions. These also run when the block sits inside a bigger proof.
`ifdef PROVE_FOO
    // Assumptions, covers and heavy helper logic. Only formal/foo.sby sets this.
`endif
`endif
```

The split matters. An assumption that leaks into a parent's proof can quietly
forbid the very case the parent needs to check.

- Write a cover for the interesting case, so that a proof can't pass because
  nothing happens.
- `UNKNOWN` means "not proven". Raise the depth: if it turns into `FAIL` you have a
  bug, and if it stays `UNKNOWN` you need an invariant.
- Use small parameters. Three or four entries show the same bugs as sixteen.

## 4. Bugs

Plant at least one realistic bug behind `` `ifdef BUG_FOO_<WHAT> `` and list it
in `library.yaml`. Run `python3 scripts/mutate.py foo`. If nothing catches it,
either a check is missing or the bug can't be seen by simulation or formal. In
the second case, explain under `escapes` what would catch it.

## 5. Tables and pages

```bash
make            # lint, simulation and proofs
make tables     # results and planted bugs, in docs/ and README.md
make docs       # docs/blocks/
```

## Changing the register map

Edit `regen/example.yaml` and run `make regen`. That rewrites the RTL, the C and
Python constants and the documentation. `make lint` fails if they are out of date.
Then connect the new ports in the `*_demo.sv` wrappers.
