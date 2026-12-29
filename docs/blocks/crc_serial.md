# bedrock_crc_serial

CRC, one bit per cycle.

A CRC is the remainder of a long division in which subtraction is XOR. Each
step shifts the remainder by one bit and subtracts the polynomial if the bit
that fell out was 1. Feed bits in transmission order: least significant bit
of each byte first if REFLECT is set, most significant first otherwise.

The defaults are CRC-32 (Ethernet, zip).

## Ports and parameters

```systemverilog
module bedrock_crc_serial #(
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
    input  logic             data,
    output logic [WIDTH-1:0] crc        // CRC of everything since clear
);
```

## Proven

- Agrees with `bedrock_crc` after every byte of any message, for CRC-32 and CRC-16/CCITT-FALSE.

Where:

- `formal/crc32.sby`: unbounded, by k-induction
- `formal/crc16.sby`: unbounded, by k-induction, with `WIDTH=16`, `POLY=16'h1021`, `INIT=16'hFFFF`, `REFLECT=1'b0`, `XOR_OUT=16'h0000`

## Simulated

- `published_check_value`
- `random_messages`

## Limits

- Whether the result is the right CRC is a question about the standard, so simulation answers it by comparing with Python's `zlib` and `binascii`.

## Run it

```bash
make sim-crc
make formal-crc32
make formal-crc16
```
