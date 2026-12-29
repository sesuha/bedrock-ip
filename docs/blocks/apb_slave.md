# bedrock_apb_slave

APB front end for a register core.

Every transfer takes two cycles: setup (psel high, penable low), then access
(penable high). The answer is registered during setup, so prdata and pslverr
come straight from flip-flops and there are never wait states.

## Ports and parameters

```systemverilog
module bedrock_apb_slave #(
    parameter int unsigned ADDR_W = 5
) (
    input  logic              clk,
    input  logic              rst_n,          // synchronous, active-low

    input  logic              psel,
    input  logic              penable,
    input  logic              pwrite,
    input  logic [ADDR_W-1:0] paddr,          // the two low bits are ignored
    input  logic [31:0]       pwdata,
    input  logic [3:0]        pstrb,
    output logic              pready,
    output logic [31:0]       prdata,
    output logic              pslverr,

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

A write to LED and a read of it. Two cycles each.

```text
cycle     | 0  | 1  | 2  | 3  | 4  | 5  |
psel      |____|----|----|----|----|____|
penable   |____|____|----|____|----|____|
pwrite    |____|----|----|____|____|____|
paddr     |    | C  | C  | C  | C  |    |
pwdata    |    | 15 | 15 |    |    |    |
prdata    |    |    | 1  |    | 15 |    |
led_value | 1  | 1  | 1  | 15 | 15 | 15 |
```

## Proven

- After any sequence of legal transfers, a read returns the last value written, byte by byte.
- Each write reaches the register core exactly once.
- `pslverr` is right for every address.

Where:

- `formal/apb_slave.sby`: unbounded, by k-induction

## Simulated

- `random_access`: Random reads and writes, back to back or with gaps, against a model.
- `write_strobes_once`: The core sees exactly one write per transfer.

## Limits

- No wait states, so the register core must answer within a cycle.
- APB4 without `PPROT`.

## Run it

```bash
make sim-apb_demo
make formal-apb_slave
```
