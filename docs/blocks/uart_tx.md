# bedrock_uart_tx

UART transmitter: 8 data bits, no parity, 1 stop bit, least significant
bit first.

At 27 MHz, 115,200 baud is 234.375 clocks per bit. Using 234 makes the
transmitter 0.16% fast, which any receiver tolerates.

## Ports and parameters

```systemverilog
module bedrock_uart_tx #(
    parameter int unsigned CLKS_PER_BIT = 234    // at least 4
) (
    input  logic       clk,
    input  logic       rst_n,                    // synchronous, active-low
    input  logic       s_valid,
    output logic       s_ready,                  // high while idle
    input  logic [7:0] s_data,
    output logic       tx                        // registered; idles high
);
```

## Timing

The byte 0x35, sampled once per bit. The start bit is 0, then 1, 0, 1, 0, 1, 1, 0, 0, then the stop bit.

```text
bit     | 0  | 1  | 2  | 3  | 4  | 5  | 6  | 7  | 8  | 9  | 10 | 11 |
s_ready |----|____|____|____|____|____|____|____|____|____|____|----|
tx      |----|____|----|____|----|____|----|----|____|____|----|----|
```

## Proven

- The line carries exactly the start bit, eight data bits and stop bit of the byte accepted, each for `CLKS_PER_BIT` clocks.
- The line is high whenever nothing is being sent.
- Connected to `bedrock_uart_rx`, every byte arrives intact (bounded).

Where:

- `formal/uart_tx.sby`: unbounded, by k-induction, with `CLKS_PER_BIT=4`
- `formal/uart_loop.sby`: no failure within 95 clocks of reset

## Simulated

- `every_byte`: Every value, back to back, in random order (a sample at the slow rate).
- `bit_width`: Every bit of 0x55 lasts exactly CLKS_PER_BIT clocks.
- `idles_high`: High in reset and while there is nothing to send.

## Limits

- 8N1 only, with a fixed rate.

## Run it

```bash
make sim-uart_tx
make formal-uart_tx
make formal-uart_loop
```
