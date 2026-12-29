# bedrock_uart_rx

UART receiver: 8 data bits, no parity, 1 stop bit, least significant first.

There is no shared clock. The falling edge of the start bit is the only
timing reference: wait half a bit, check the line is still low, then sample
every full bit from there. Each sample lands mid-bit, and clock mismatch has
only ten bits to build up before the next start bit resets it.

The output is a strobe, not a valid/ready stream, because a serial line
can't be stalled. Put a FIFO behind it if the consumer may be busy.

## Ports and parameters

```systemverilog
module bedrock_uart_rx #(
    parameter int unsigned CLKS_PER_BIT = 234    // at least 4
) (
    input  logic       clk,
    // The synchronizer clears asynchronously and everything else synchronously,
    // which is fine because rst_n is released in step with clk.
    input  logic       rst_n,                    // synchronous, active-low
    input  logic       rx,                       // asynchronous; idles high
    output logic       rx_valid,                 // high for one cycle per frame
    output logic [7:0] rx_data,
    output logic       rx_frame_err              // with rx_valid: stop bit was low
);
```

## Proven

- Every bit is sampled in its middle, counted from the start edge as the receiver sees it.
- `rx_valid` is a one-cycle strobe, and `rx_frame_err` only comes with it.
- Connected to `bedrock_uart_tx`, every byte arrives intact (bounded).

Where:

- `formal/uart_rx.sby`: unbounded, by k-induction, with `CLKS_PER_BIT=4`
- `formal/uart_loop.sby`: no failure within 95 clocks of reset

## Simulated

- `every_byte`: All 256 values back to back from a sender up to 2% off.
- `too_far_off`: At 8% the samples slide out of their bits, so most bytes must fail.
- `glitch_ignored`: A low pulse shorter than half a bit isn't a start bit.
- `missing_stop_bit`: Flagged once, even if the line stays low, and the next byte is fine.

## Limits

- 8N1 only, with a fixed rate and one sample per bit. There is no majority vote, so noise in the middle of a bit gets through.
- Removing the input synchronizer gets past every check here. See [bug injection](../bug-injection.md).

## Run it

```bash
make sim-uart_rx
make formal-uart_rx
make formal-uart_loop
```
