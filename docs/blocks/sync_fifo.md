# bedrock_sync_fifo

Synchronous FIFO with a valid/ready stream on each side.

The pointers are one bit wider than the address. That bit records which lap
each pointer is on, so "empty" (pointers equal) and "full" (one lap apart)
look different even though both address the same entry.

## Ports and parameters

```systemverilog
module bedrock_sync_fifo #(
    parameter int unsigned WIDTH = 8,
    parameter int unsigned DEPTH = 16         // a power of two, at least 2
) (
    input  logic                   clk,
    input  logic                   rst_n,     // synchronous, active-low

    input  logic                   s_valid,
    output logic                   s_ready,
    input  logic [WIDTH-1:0]       s_data,

    output logic                   m_valid,
    input  logic                   m_ready,
    output logic [WIDTH-1:0]       m_data,

    output logic [$clog2(DEPTH):0] level      // entries held, 0 to DEPTH
);
```

## Timing

Three items in, then out, with one stall. An item can be read the cycle after it is written.

```text
cycle   | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  |
s_valid |____|----|----|----|____|____|____|____|
s_ready |----|----|----|----|----|----|----|----|
s_data  |    | A0 | A1 | A2 |    |    |    |    |
m_valid |____|____|----|----|----|----|----|____|
m_ready |____|____|____|----|----|____|----|----|
m_data  |    |    | A0 | A0 | A1 | A2 | A2 |    |
level   | 0  | 0  | 1  | 2  | 2  | 1  | 1  | 0  |
```

## Proven

- Every item comes out once, in the order it went in.
- `level` is exactly the number of items stored, and never exceeds `DEPTH`.
- `s_ready` is high exactly when there is room, `m_valid` exactly when there is something to read.

Where:

- `formal/sync_fifo.sby`: unbounded, by k-induction, with `WIDTH=4`, `DEPTH=4`

## Simulated

- `random_traffic`: Every item comes out once, in order, at any mix of stall rates.
- `fill_and_drain`: Fill it, check that one more is refused, then empty it.

## Limits

- The memory is read combinationally, so it maps to distributed RAM or flip-flops, not block RAM.

## Run it

```bash
make sim-sync_fifo
make formal-sync_fifo
```
