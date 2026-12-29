# bedrock_handshake_sync

Carries an occasional multi-bit value into another clock domain.

The value itself is never synchronized. The source holds it still and flips
req; by the time req has crossed, the value has been stable for at least one
destination cycle. ack comes back the same way and allows the next one. A
transfer takes about two cycles of each clock, so use an async FIFO for a
stream.

m_data comes straight from source-domain registers. In the timing tool,
limit its delay to one dst_clk period.

## Ports and parameters

```systemverilog
module bedrock_handshake_sync #(
    parameter int unsigned WIDTH = 8
) (
    input  logic             src_clk,
    input  logic             src_rst_n,     // asynchronous assert, synchronous release
    input  logic             s_valid,
    output logic             s_ready,
    input  logic [WIDTH-1:0] s_data,

    input  logic             dst_clk,
    input  logic             dst_rst_n,     // asynchronous assert, synchronous release
    output logic             m_valid,
    input  logic             m_ready,
    output logic [WIDTH-1:0] m_data
);
```

## Timing

One value crossing. Both clocks are the same here, to keep the picture simple. (`req` and `ack` are internal.)

```text
cycle   | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  |
s_valid |____|----|____|____|____|____|____|____|
s_ready |----|----|____|____|____|____|____|----|
s_data  |    | A0 |    |    |    |    |    |    |
req     |____|____|----|----|----|----|----|----|
m_valid |____|____|____|____|----|____|____|____|
m_ready |----|----|----|----|----|----|----|----|
m_data  |    |    |    |    | A0 |    |    |    |
ack     |____|____|____|____|____|----|----|----|
```

## Proven

- Every value arrives once and in order, for every clock ratio and phase.
- `m_data` doesn't change while `m_valid` is high.

Where:

- `formal/handshake_sync.sby`: unbounded, by k-induction, with `WIDTH=4`

## Simulated

- `random_values`: Every value arrives once, in order, whatever the clock ratio.

## Limits

- Slow by design. Use the async FIFO for a stream.
- Reset both sides together.

## Run it

```bash
make sim-handshake_sync
make formal-handshake_sync
```
