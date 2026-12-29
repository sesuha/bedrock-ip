# bedrock_axil_slave

AXI4-Lite front end for a register core.

AXI4-Lite is five valid/ready handshakes plus rules about which may wait for
which. A skid buffer on each input channel registers its ready, so there is
no combinational path from any AXI input to any AXI output, which AXI
forbids. It also lets address and data arrive in either order, and moves one
transfer per cycle.

## Ports and parameters

```systemverilog
module bedrock_axil_slave #(
    parameter int unsigned ADDR_W = 5
) (
    input  logic              clk,
    input  logic              rst_n,          // synchronous, active-low

    input  logic              s_axil_awvalid,
    output logic              s_axil_awready,
    input  logic [ADDR_W-1:0] s_axil_awaddr,  // the two low bits are ignored
    input  logic [2:0]        s_axil_awprot,  // ignored
    input  logic              s_axil_wvalid,
    output logic              s_axil_wready,
    input  logic [31:0]       s_axil_wdata,
    input  logic [3:0]        s_axil_wstrb,
    output logic              s_axil_bvalid,
    input  logic              s_axil_bready,
    output logic [1:0]        s_axil_bresp,

    input  logic              s_axil_arvalid,
    output logic              s_axil_arready,
    input  logic [ADDR_W-1:0] s_axil_araddr,  // the two low bits are ignored
    input  logic [2:0]        s_axil_arprot,  // ignored
    output logic              s_axil_rvalid,
    input  logic              s_axil_rready,
    output logic [31:0]       s_axil_rdata,
    output logic [1:0]        s_axil_rresp,

    output logic              wr_en,          // register core port
    output logic [ADDR_W-1:2] wr_addr,
    output logic [31:0]       wr_data,
    output logic [3:0]        wr_strb,
    input  logic              wr_err,
    output logic [ADDR_W-1:2] rd_addr,
    input  logic [31:0]       rd_data,
    input  logic              rd_err
);
```

## Timing

The data arrives three cycles before the address. Nothing happens until both are there.

```text
cycle     | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  | 8  |
awvalid   |____|____|____|----|____|____|____|____|____|
awready   |----|----|----|----|----|----|----|----|----|
awaddr    |    |    |    | C  |    |    |    |    |    |
wvalid    |----|____|____|____|____|____|____|____|____|
wready    |----|----|----|----|----|----|----|----|----|
wdata     | 15 |    |    |    |    |    |    |    |    |
bvalid    |____|____|____|____|____|----|____|____|____|
bready    |----|----|----|----|----|----|----|----|----|
led_value | 1  | 1  | 1  | 1  | 1  | 15 | 15 | 15 | 15 |
```

## Proven

- The n-th write uses the n-th address with the n-th data and strobes, whichever arrived first. The same goes for reads.
- Every response has a cause, comes in order, carries what the register core said, and holds still while stalled.
- No AXI input reaches an AXI output through logic alone. `make lint-paths` checks this on the netlist of `bedrock_axil_demo`, which is this block with its registers attached.
- It also satisfies ZipCPU's independent [AXI4-Lite properties](https://github.com/ZipCPU/wb2axip) (bounded), which the Makefile downloads.

Where:

- `formal/axil_slave.sby`: unbounded, by k-induction, with `ADDR_W=4`
- `formal/axil_faxil.sby`: no failure within 25 clocks of reset

## Simulated

- `random_access`: Random reads and writes, byte strobes and bad addresses, against a model.
- `pipelined`: Many writes and reads in flight, answered in order; one per cycle at best.
- `data_before_address`: W alone gets no response; AW completes it.
- `interrupt_races`: Hardware sets a w1c bit around the moment software clears it.
- `status_is_live`

## Limits

- `AWPROT` and `ARPROT` are ignored.
- The register core must answer within a cycle.

## Run it

```bash
make sim-axil_demo
make formal-axil_slave
make formal-axil_faxil
```
