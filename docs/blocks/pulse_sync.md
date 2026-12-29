# bedrock_pulse_sync

Carries one-cycle pulses into another clock domain.

Each pulse flips a toggle. A level is safe to synchronize, and an edge
detector on the far side turns every flip back into a pulse.

Pulses must be further apart than one dst_clk period, or the toggle can flip
twice between two samples and both pulses vanish. Allow two periods in a
real design. There is no feedback, so the sender can't tell.

## Ports and parameters

```systemverilog
module bedrock_pulse_sync (
    input  logic src_clk,
    input  logic src_rst_n,     // asynchronous assert, synchronous release
    input  logic src_pulse,

    input  logic dst_clk,
    input  logic dst_rst_n,     // asynchronous assert, synchronous release
    output logic dst_pulse      // each high cycle is one event
);
```

## Timing

One pulse crossing. Both clocks are the same here, to keep the picture simple. (`toggle`, `synced` and `last` are internal.)

```text
cycle     | 0  | 1  | 2  | 3  | 4  | 5  |
src_pulse |____|----|____|____|____|____|
toggle    |____|____|----|----|----|----|
synced    |____|____|____|____|----|----|
last      |____|____|____|____|____|----|
dst_pulse |____|____|____|____|----|____|
```

## Proven

- With legal spacing, every source pulse gives exactly one destination pulse, for every clock ratio and phase.

Where:

- `formal/pulse_sync.sby`: unbounded, by k-induction

## Simulated

- `legal_spacing`: N pulses in, exactly N out, as long as they are over one dst period apart.
- `too_close`: Two pulses inside one dst period cancel out: this is the documented limit.

## Limits

- Pulses that come too close together are lost, and nothing reports it.

## Run it

```bash
make sim-pulse_sync
make formal-pulse_sync
```
