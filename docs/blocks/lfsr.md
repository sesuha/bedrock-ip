# bedrock_lfsr

Linear-feedback shift register (Fibonacci form).

TAPS has bit n-1 set for each tap n in the usual tables, so taps 8,6,5,4 are
8'b1011_1000. With a maximal-length set the sequence repeats after
2^WIDTH - 1 steps and visits every value except zero.

## Ports and parameters

```systemverilog
module bedrock_lfsr #(
    parameter int unsigned      WIDTH = 8,
    parameter logic [WIDTH-1:0] TAPS  = 8'hB8,
    parameter logic [WIDTH-1:0] SEED  = 1        // must not be zero
) (
    input  logic             clk,
    input  logic             rst_n,              // synchronous, active-low
    input  logic             en,
    output logic [WIDTH-1:0] state
);
```

## Timing

The first states from the seed, with one cycle disabled.

```text
cycle | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  |
en    |____|----|----|----|____|----|----|----|
state | 1  | 1  | 2  | 4  | 8  | 8  | 11 | 23 |
```

## Proven

- The state is never zero, which would stop the sequence for good.
- Reset loads `SEED`.

Where:

- `formal/lfsr.sby`: unbounded, by k-induction

## Simulated

- `full_period`: Matches a Python model and visits every non-zero state exactly once.
- `enable`: Holds its state while en is low.

## Limits

- The full period depends on the taps. It is checked for 8 bits (8, 6, 5, 4) and 16 bits (16, 15, 13, 4).
- Not for cryptography. A few output bits give away the whole sequence.

## Run it

```bash
make sim-lfsr
make formal-lfsr
```
