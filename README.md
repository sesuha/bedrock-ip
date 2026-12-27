# bedrock-ip

A small library of SystemVerilog IP blocks, each one linted, simulated with
cocotb and formally verified with SymbiYosys.

**Status:** toolchain only. The one block so far is a counter that exercises the
whole flow.

| Block | Lint | Simulation | Formal |
|---|---|---|---|
| `bedrock_counter` | Verilator `-Wall` | 1,000 random cycles against a Python model | unbounded proof (k-induction), one cover |

## Run it

You need Docker, and a Linux or WSL2 shell.

```bash
docker build -t bedrock-ip .
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/work" bedrock-ip make
```

`make` runs `lint`, `sim` and `formal`, the same three targets as CI. The others:

| Target | Does |
|---|---|
| `make fpga` | Builds a Tang Nano 20K bitstream, `build/blinky.fs` |
| `make sky130` | Reports sky130 cell area (area only, not timing) |
| `make load` | Loads the bitstream; needs the board and a native openFPGALoader |
| `make clean` | Deletes everything generated |

### Waveforms

Add `-e WAVES=1` to the `docker run` line and use `make sim` to record
`build/counter_verilator/dump.vcd`. A failing proof writes its trace under
`formal/counter_prove/engine_0/`. Open either file with GTKWave or Surfer.

### Known limit

`SIM=icarus` doesn't work in this image: the Icarus bundled with OSS CAD Suite
ships an older libexpat than Ubuntu's Python needs. Verilator is the supported
simulator.

## Conventions

- Streams use valid/ready. A transfer happens on a rising edge where both are
  high. Inputs are `s_*`, outputs are `m_*`.
- `valid` never waits for `ready`, and it holds, with its data, until the transfer.
- Single-clock blocks use a synchronous active-low `rst_n`. Dual-clock blocks
  assert reset asynchronously and release it synchronously, one reset per domain.
- Formal properties sit at the bottom of each RTL file, inside `` `ifdef FORMAL ``.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
