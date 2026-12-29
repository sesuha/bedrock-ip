# bedrock_sync_2ff

Two-flip-flop synchronizer.

A flip-flop that samples a changing signal can hover between 0 and 1. The
first stage may do that; it then has a whole clock period to settle before
the second stage looks. Rules for using it:
  - d must come straight from a flip-flop in its own domain, never from logic.
  - WIDTH > 1 is only safe if at most one bit changes at a time (Gray code),
    because each bit may arrive in a different cycle.
  - Nothing but the second stage may use the first stage's output.

## Ports and parameters

```systemverilog
module bedrock_sync_2ff #(
    parameter int unsigned      WIDTH       = 1,
    parameter logic [WIDTH-1:0] RESET_VALUE = '0
) (
    input  logic             clk,       // destination clock
    input  logic             rst_n,     // asynchronous assert, synchronous release
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);
```

## Proven

- `q` is `d` from two clocks earlier.
- Reset sets `q` to `RESET_VALUE` at once, without waiting for a clock.

Where:

- `formal/sync_2ff.sby`: unbounded, by k-induction

## Limits

- Neither simulation nor formal models metastability. What makes this block work is the time it allows for settling, which no check here can see.
- Two flip-flops make failures very rare, not impossible.

## Run it

```bash
make formal-sync_2ff
```
