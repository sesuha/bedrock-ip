# bedrock_rr_arbiter

Round-robin arbiter.

mask marks the requesters that haven't had their turn this round. The lowest
requester inside the mask wins; if there is none, a new round starts and the
lowest requester overall wins. Priority moves only when ack is high.

## Ports and parameters

```systemverilog
module bedrock_rr_arbiter #(
    parameter int unsigned N = 4
) (
    input  logic         clk,
    input  logic         rst_n,     // synchronous, active-low
    input  logic [N-1:0] req,       // hold each request until it is granted
    input  logic         ack,       // the granted requester was served this cycle
    output logic [N-1:0] gnt        // one-hot, or zero if nobody asks
);
```

## Timing

`ack` is low in cycle 1, so requester 1 keeps the grant. (`mask` is internal; values are hexadecimal.)

```text
cycle | 0  | 1  | 2  | 3  | 4  | 5  | 6  |
req   | B  | B  | B  | B  | B  | 8  | 0  |
ack   |----|____|----|----|----|----|----|
gnt   | 1  | 2  | 2  | 8  | 1  | 8  | 0  |
mask  | F  | E  | E  | C  | 0  | E  | 0  |
```

## Proven

- At most one grant, only to a requester, and always one if anybody asks.
- Priority doesn't move unless `ack` is high.
- A requester that keeps asking waits for at most `N`-1 others to be served.

Where:

- `formal/rr_arbiter.sby`: unbounded, by k-induction, with `N=4`

## Simulated

- `random_requests`: Legal grants, and nobody waits for more than N-1 others.
- `everyone_asks`: Under full load the grant simply rotates.

## Limits

- `gnt` depends on `req` through logic. Register it if timing is tight.
- The fairness bound only covers a request that is held until it is granted.

## Run it

```bash
make sim-rr_arbiter
make formal-rr_arbiter
```
