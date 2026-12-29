# bedrock_skid_buffer

Skid buffer: registers valid, data *and* ready without losing throughput.

Because s_ready is registered, the sender learns about a stall one cycle
late, and one more item is already on its way. That item lands in the spare
register. s_ready is low exactly while the spare is occupied.

## Ports and parameters

```systemverilog
module bedrock_skid_buffer #(
    parameter int unsigned WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst_n,     // synchronous, active-low

    input  logic             s_valid,
    output logic             s_ready,
    input  logic [WIDTH-1:0] s_data,

    output logic             m_valid,
    input  logic             m_ready,
    output logic [WIDTH-1:0] m_data
);
```

## Timing

`m_ready` drops for one cycle. `s_ready` follows a cycle later, and A2 waits in the spare register.

```text
cycle   | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  |
s_valid |----|----|----|----|----|----|____|____|
s_ready |----|----|----|____|----|----|----|----|
s_data  | A0 | A1 | A2 | A3 | A3 | A4 |    |    |
m_valid |____|----|----|----|----|----|----|____|
m_ready |----|----|____|----|----|----|----|----|
m_data  |    | A0 | A1 | A1 | A2 | A3 | A4 |    |
```

## Proven

- Every item comes out once, in order.
- While `m_valid` is high and `m_ready` low, `m_valid` and `m_data` don't change.
- If `m_ready` stays high, so does `s_ready`, and an item moves every cycle.
- No input reaches an output through logic alone (`make lint-paths` checks this on the netlist).

Where:

- `formal/skid_buffer.sby`: unbounded, by k-induction, with `WIDTH=4`

## Simulated

- `random_traffic`: Every item comes out once, in order, at any mix of stall rates.

## Limits

- Adds one cycle of latency.

## Run it

```bash
make sim-skid_buffer
make formal-skid_buffer
```
