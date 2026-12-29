# bedrock-ip

[![ci](https://github.com/sesuha/bedrock-ip/actions/workflows/ci.yml/badge.svg)](https://github.com/sesuha/bedrock-ip/actions/workflows/ci.yml)

Small SystemVerilog building blocks for FPGA and ASIC designs. All of them are
formally verified with SymbiYosys. Most are also simulated with cocotb and tested
against bugs planted in them on purpose.

## Results

<!-- results:begin -->
| Block | Parameters | LUT | FF | RAM16 | Fmax (MHz) | sky130 (µm²) | Items checked in simulation | Proof |
|---|---|---|---|---|---|---|---|---|
| [`bedrock_sync_fifo`](docs/blocks/sync_fifo.md) | WIDTH=8, DEPTH=16 | 28 | 14 | 2 | 270 | 5,503 | 90,000 | unbounded |
| [`bedrock_skid_buffer`](docs/blocks/skid_buffer.md) | WIDTH=8 | 13 | 18 |  | 531 | 559 | 90,000 | unbounded |
| [`bedrock_rr_arbiter`](docs/blocks/rr_arbiter.md) | N=4 | 21 | 4 |  | 169 | 251 | 13,555 | unbounded |
| [`bedrock_lfsr`](docs/blocks/lfsr.md) | WIDTH=16, TAPS=16'hD008 | 2 | 16 |  | 694 | 553 | 65,790 | unbounded |
| [`bedrock_crc_serial`](docs/blocks/crc_serial.md) | WIDTH=32 (CRC-32) | 47 | 32 |  | 573 | 1,504 | 1,200 | unbounded |
| [`bedrock_crc`](docs/blocks/crc.md) | WIDTH=32 (CRC-32) | 82 | 32 |  | 386 | 1,789 | 1,200 | unbounded |
| [`bedrock_sync_2ff`](docs/blocks/sync_2ff.md) | WIDTH=1 | 1 | 2 |  | 351 | 50 | none | unbounded |
| [`bedrock_bin2gray`](docs/blocks/bin2gray.md) | WIDTH=5 | 4 | 0 |  | no clock | 35 | none | unbounded |
| [`bedrock_gray2bin`](docs/blocks/gray2bin.md) | WIDTH=5 | 4 | 0 |  | no clock | 65 | none | unbounded |
| [`bedrock_pulse_sync`](docs/blocks/pulse_sync.md) | none | 4 | 4 |  | 326 / 327 | 118 | 1,800 | unbounded |
| [`bedrock_handshake_sync`](docs/blocks/handshake_sync.md) | WIDTH=8 | 8 | 14 |  | 253 / 279 | 434 | 9,000 | unbounded |
| [`bedrock_async_fifo`](docs/blocks/async_fifo.md) | WIDTH=8, DEPTH=16 | 50 | 38 | 2 | 141 / 151 | 6,510 | 54,000 | unbounded |
| [`bedrock_uart_tx`](docs/blocks/uart_tx.md) | CLKS_PER_BIT=234 | 38 | 21 |  | 305 | 875 | 288 | unbounded + BMC to 95 |
| [`bedrock_uart_rx`](docs/blocks/uart_rx.md) | CLKS_PER_BIT=234 | 44 | 28 |  | 260 | 1,050 | 1,536 | unbounded + BMC to 95 |
| [`bedrock_spi_master`](docs/blocks/spi_master.md) | CLKS_PER_HALF=4 | 52 | 31 |  | 347 | 1,328 | 2,133 | BMC to 60 |
| [`bedrock_demo_regs`](docs/blocks/demo_regs.md) | none | 105 | 43 |  | 272 | 1,838 | 11,100 | unbounded |
| [`bedrock_apb_slave`](docs/blocks/apb_slave.md) | ADDR_W=8 | 4 | 33 |  | 499 | 1,011 | 5,000 | unbounded |
| [`bedrock_axil_slave`](docs/blocks/axil_slave.md) | ADDR_W=8 | 66 | 138 |  | 323 | 4,254 | 6,100 | unbounded + BMC to 25 |
| [`bedrock_uart_axil_bridge`](docs/blocks/uart_axil_bridge.md) | TIMEOUT_CLKS=2700000 | 108 | 116 |  | 257 | 4,305 | 203 | unbounded |
<!-- results:end -->

LUT and flip-flop counts are for a Gowin GW2AR-18. Fmax is a place-and-route
estimate, not a measurement, and sky130 area is before layout. "Unbounded" means
proven for all time; "BMC to N" means no failure within N clocks of reset.
[How these are measured](docs/results.md) · [One page per block](docs/blocks/README.md)

## Planted bugs

A test suite that has never failed proves little. So each bug below is switched on
in turn, and the block's normal tests and proofs run against it.

<!-- bugs:begin -->
23 of 25 planted bugs are caught by at least one check.

| Block | Planted bug | Simulation | Formal | Structure |
|---|---|---|---|---|
| `bedrock_sync_fifo` | Full flag one entry late | `random_traffic` | `a_ready`, step 6 | n/a |
| `bedrock_sync_fifo` | `m_valid` stuck at 1 | `random_traffic` | `a_valid`, step 2 | n/a |
| `bedrock_sync_fifo` | Simultaneous push and pop loses the pop | `random_traffic` | `a_level`, step 4 | n/a |
| `bedrock_skid_buffer` | Late item never goes to the spare (item lost) | `random_traffic` | `a_count`, step 4 | missed |
| `bedrock_skid_buffer` | Spare never marked empty again (item repeats) | `random_traffic` | `a_count`, step 5 | missed |
| `bedrock_rr_arbiter` | Mask never updates (starvation) | `random_requests` | `a_progress`, step 3 | n/a |
| `bedrock_rr_arbiter` | Priority moves on without `ack` | `random_requests` | `a_hold`, step 3 | n/a |
| `bedrock_lfsr` | One tap too many | `full_period` | missed | n/a |
| `bedrock_crc` | Bits of each byte taken in the wrong order | `published_check_value` | `a_agree`, step 10 | n/a |
| `bedrock_pulse_sync` | Only rising edges of the toggle count (every second pulse lost) | `legal_spacing` | `a_none_lost`, step 9 | n/a |
| `bedrock_handshake_sync` | Sender doesn't wait for the acknowledge | `random_values` | `a_count`, step 4 | n/a |
| `bedrock_async_fifo` | Full compare inverts only the top bit | `random_traffic` | `a_no_over`, step 10 | n/a |
| `bedrock_async_fifo` | Binary pointers cross instead of Gray | missed | `a_wgray`, step 4 | n/a |
| `bedrock_async_fifo` | Gray pointer crosses without its own register | missed | missed | n/a |
| `bedrock_uart_tx` | Sends the most significant bit first | `every_byte` | `a_shift`, step 3 | n/a |
| `bedrock_uart_rx` | Samples at the bit edge instead of the middle | `every_byte` | `a_mid_start`, step 5 | n/a |
| `bedrock_uart_rx` | Input synchronizer removed | missed | missed | n/a |
| `bedrock_spi_master` | `cpha` ignored (modes 1 and 3 broken) | `bursts` | `a_mosi_stable`, step 5 | n/a |
| `bedrock_demo_regs` | Clearing a `w1c` bit beats an event in the same cycle (event lost) | `interrupt_races` | `a_irq`, step 3 | n/a |
| `bedrock_apb_slave` | Write strobe also active in the setup phase | `write_strobes_once` | `a_write_once`, step 4 | missed |
| `bedrock_axil_slave` | `BVALID` drops before `BREADY` | `random_access` | `a_b_count`, step 5 | missed |
| `bedrock_axil_slave` | `WSTRB` ignored | `random_access` | `a_write`, step 3 | missed |
| `bedrock_axil_slave` | `RDATA` changes while stalled | `pipelined` | `a_r_stable`, step 5 | missed |
| `bedrock_axil_slave` | `AWREADY` and `WREADY` depend on `VALID` through logic alone | missed | `a_aw_count`, step 2 | `s_axil_awvalid -> s_axil_awready` |
| `bedrock_uart_axil_bridge` | No timeout (one lost byte and the link is out of step for good) | `recovers_from_lost_bytes` | `a_timeout`, step 11 | n/a |
<!-- bugs:end -->

What got past everything, and what would catch it, is in
[docs/bug-injection.md](docs/bug-injection.md).

## Run it

You need Docker, and a Linux or WSL2 shell.

```bash
docker build -t bedrock-ip .
docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/work" bedrock-ip make
```

`make` runs `lint`, `sim` and `formal` on everything. For one block, use for example
`make sim-async_fifo` or `make formal-async_fifo`.

| Target | Does |
|---|---|
| `make tables` | Regenerates both tables above |
| `make docs` | Regenerates the block pages, with timing diagrams from the simulation |
| `make regen` | Regenerates the register block from `regen/example.yaml` |
| `make fpga` | Builds the Tang Nano 20K bitstreams |
| `make load-regs` | Loads `build/regs.fs`; needs the board and a native openFPGALoader |
| `make clean` | Deletes everything generated under `build/` and `formal/` |

Add `-e WAVES=1` to the `docker run` line to record a `dump.vcd` for each
simulation under `build/`. A failing proof writes its trace under
`formal/<name>_prove/engine_0/`. Open either with GTKWave or Surfer.

## On the board

`fpga/regs_top.sv` puts the register block on USB: Python, UART, bridge,
AXI4-Lite, registers, LEDs.

```bash
pip install pyserial
python fpga/host/regs_demo.py COM5      # or /dev/ttyUSB1
```

`fpga/echo_top.sv` with `fpga/host/echo_test.py` is a simpler first test. Both tops
are simulated from pin to pin, and `regs_top` with the same Python protocol code
that talks to the board.
**They build, meet timing and pass in simulation, but haven't been run on a board
yet.**

## What isn't proven

- Metastability. Neither simulation nor formal models it, and
  [two planted bugs](docs/bug-injection.md) show what that means in practice.
- Two proofs are bounded: the SPI master and the UART pair. So is the check
  against ZipCPU's AXI4-Lite properties.
- Proofs use small parameters, such as a FIFO of four entries. The `.sby` files
  state them.
- There are no timing constraints for the clock crossings.
- `SIM=icarus` doesn't work in this image: the Icarus bundled with OSS CAD Suite
  ships an older libexpat than Ubuntu's Python needs.

## More

- I²C is planned for v0.2.0.
- [Would binary pointers really break an async FIFO?](docs/gray-experiment.md)
  An experiment with a model checker.
- [Adding a block](docs/adding-a-block.md): conventions, and what the scripts expect.
- [The demo register map](docs/demo-regs.md), generated from YAML.

## Licence

Apache-2.0. See [LICENSE](LICENSE). `make formal` downloads ZipCPU's
[`faxil_slave.v`](https://github.com/ZipCPU/wb2axip) (Apache-2.0) and `make tables`
downloads the sky130 cell library; neither is part of this repository.
