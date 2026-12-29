# bedrock_async_fifo

Asynchronous FIFO: a valid/ready stream from one clock domain to another.

Each side sees an *old* value of the other side's pointer. Old information is
always safe: the writer may think the FIFO is fuller than it is and the reader
may think it is emptier, but never the dangerous opposite.

The pointers cross in Gray code, so a pointer sampled in the middle of a
change is either the old value or the new one, never a mixture. In the timing
tool, also limit the skew between the bits of each crossing pointer.

Reset both sides together. If only one side is reset the pointers disagree
about what is stored, and the FIFO delivers stale or repeated data.

## Ports and parameters

```systemverilog
module bedrock_async_fifo #(
    parameter int unsigned WIDTH = 8,
    parameter int unsigned DEPTH = 16           // a power of two, at least 4
) (
    input  logic                   wclk,
    input  logic                   wrst_n,      // asynchronous assert, synchronous release
    input  logic                   s_valid,
    output logic                   s_ready,
    input  logic [WIDTH-1:0]       s_data,
    output logic [$clog2(DEPTH):0] w_level,     // never less than what is stored

    input  logic                   rclk,
    input  logic                   rrst_n,      // asynchronous assert, synchronous release
    output logic                   m_valid,
    input  logic                   m_ready,
    output logic [WIDTH-1:0]       m_data,
    output logic [$clog2(DEPTH):0] r_level      // never more than what is stored
);
```

## Timing

Three items crossing, sampled on `wclk`. Both clocks are the same here, to keep the picture simple. `r_level` lags on the way up and `w_level` on the way down.

```text
cycle   | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  | 8  | 9  | 10 | 11 | 12 |
s_valid |____|----|----|----|____|____|____|____|____|____|____|____|____|
s_data  |    | A0 | A1 | A2 |    |    |    |    |    |    |    |    |    |
w_level | 0  | 0  | 1  | 2  | 3  | 3  | 3  | 3  | 3  | 2  | 1  | 0  | 0  |
m_valid |____|____|____|____|----|----|----|----|----|____|____|____|____|
m_ready |____|____|____|____|____|____|----|----|----|----|----|----|----|
m_data  |    |    |    |    | A0 | A0 | A0 | A1 | A2 |    |    |    |    |
r_level | 0  | 0  | 0  | 0  | 1  | 2  | 3  | 2  | 1  | 0  | 0  | 0  | 0  |
```

## Proven

- Every item comes out once and in order, for every clock ratio and phase.
- It never overflows and never hands out an item that isn't there.
- `w_level` is never less than what is stored, and `r_level` never more.
- The pointers that cross change at most one bit at a time.

Where:

- `formal/async_fifo.sby`: unbounded, by k-induction, with `WIDTH=4`, `DEPTH=4`

## Simulated

- `random_traffic`: Every item crosses once, in order, at unrelated clock periods.
- `read_clock_stops`: The writer sees a full FIFO and stalls; nothing is lost.

## Limits

- Reset both sides together.
- The constraints a real design needs (bounded skew between pointer bits) aren't written here, because nextpnr has no way to express them.
- [Would binary pointers really break it?](../gray-experiment.md)

## Run it

```bash
make sim-async_fifo
make formal-async_fifo
```
