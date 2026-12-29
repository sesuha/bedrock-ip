# bedrock_crc

CRC, one byte per cycle.

The same long division as bedrock_crc_serial with eight steps unrolled into
combinational logic. formal/crc_equiv.sv proves that the two agree.

The defaults are CRC-32 (Ethernet, zip).

## Ports and parameters

```systemverilog
module bedrock_crc #(
    parameter int unsigned      WIDTH   = 32,
    parameter logic [WIDTH-1:0] POLY    = 32'h04C1_1DB7,
    parameter logic [WIDTH-1:0] INIT    = 32'hFFFF_FFFF,
    parameter bit               REFLECT = 1'b1,
    parameter logic [WIDTH-1:0] XOR_OUT = 32'hFFFF_FFFF
) (
    input  logic             clk,
    input  logic             rst_n,     // synchronous, active-low
    input  logic             clear,     // start a new message; wins over en
    input  logic             en,
    input  logic [7:0]       data,
    output logic [WIDTH-1:0] crc        // CRC of every byte since clear
);
```

## Timing

The first bytes of `123456789`. The result of each byte appears a cycle later.

```text
cycle |    0     |    1     |    2     |    3     |    4     |    5     |
clear |----------|__________|__________|__________|__________|__________|
en    |__________|----------|----------|----------|----------|__________|
data  |          |    31    |    32    |    33    |    34    |          |
crc   |    0     |    0     | 83DCEFB7 | 4F5344CD | 884863D2 | 9BE3E0A3 |
```

## Proven

- Agrees with `bedrock_crc_serial` after every byte of any message, for CRC-32 and CRC-16/CCITT-FALSE.

Where:

- `formal/crc32.sby`: unbounded, by k-induction
- `formal/crc16.sby`: unbounded, by k-induction, with `WIDTH=16`, `POLY=16'h1021`, `INIT=16'hFFFF`, `REFLECT=1'b0`, `XOR_OUT=16'h0000`

## Simulated

- `published_check_value`
- `random_messages`

## Limits

- Whether the result is the right CRC is a question about the standard, so simulation answers it by comparing with Python's `zlib` and `binascii`.
- Whole bytes only.

## Run it

```bash
make sim-crc
make formal-crc32
make formal-crc16
```
